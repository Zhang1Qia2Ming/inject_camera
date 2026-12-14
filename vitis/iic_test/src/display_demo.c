
/* ------------------------------------------------------------ */
/*				Include File Definitions						*/
/* ------------------------------------------------------------ */

#include "display_demo.h"
#include <stdio.h>
#include "math.h"
#include <ctype.h>
#include <stdlib.h>
#include "xil_types.h"
#include "xil_cache.h"
#include "xil_io.h"
#include "xparameters.h"
#include "xtime_l.h"
#include "xuartps_hw.h"
#include "xiicps.h"
#include "i2c/PS_i2c.h"
#include "xgpiops.h"
#include "sleep.h"

#include "maxchip.h"
#include "config.h"
#include "xcsiss.h"
#include <string.h>
#include "video_format.h"

#define CAM_EMIO	78

#ifdef XPAR_AXI_VDMA_0_DEVICE_ID
#include "xaxivdma.h"

/* One image, no embedded lines. Three slots per lane.
 * HPM0_LPD maps 0x80000000. add_pcie3.tcl leaves the three VDMA
 * register blocks on that aperture, 64K apart, with the CSI RX at 0x80010000. */
#define VDMA0_BASE      0x80000000u
#define VDMA1_BASE      0x80020000u
#define VDMA2_BASE      0x80030000u
#define LANE0_BASE      0x10000000u

static int frame_vdma_one(u16 device_id, u32 base, u32 buf)
{
	XAxiVdma vdma;
	XAxiVdma_Config *cfg;
	XAxiVdma_DmaSetup wr;
	XAxiVdma_DmaSetup rd;
	u32 addr;
	int i;
	int status;

	cfg = XAxiVdma_LookupConfig(device_id);
	if (!cfg) {
		xil_printf("vdma %u lookup failed\r\n", device_id);
		return XST_DEVICE_NOT_FOUND;
	}

	if (cfg->BaseAddress != base)
		xil_printf("vdma base 0x%08x expected 0x%08x\r\n",
			cfg->BaseAddress, base);

	status = XAxiVdma_CfgInitialize(&vdma, cfg, cfg->BaseAddress);
	if (status != XST_SUCCESS) {
		xil_printf("vdma 0x%08x cfg failed %d\r\n", base, status);
		return status;
	}

	memset(&wr, 0, sizeof(wr));
	wr.VertSizeInput = VIDEO_VSIZE;
	wr.HoriSizeInput = VIDEO_HSIZE;
	wr.Stride = VIDEO_HSIZE;
	wr.FrameDelay = 0;
	wr.EnableCircularBuf = 1;
	wr.EnableSync = 0;
	wr.PointNum = 0;
	wr.EnableFrameCounter = 0;
	wr.FixedFrameStoreAddr = 0;
	status = XAxiVdma_DmaConfig(&vdma, XAXIVDMA_WRITE, &wr);
	if (status != XST_SUCCESS)
		return status;

	memset(&rd, 0, sizeof(rd));
	rd.VertSizeInput = VIDEO_VSIZE;
	rd.HoriSizeInput = VIDEO_HSIZE;
	rd.Stride = VIDEO_HSIZE;
	rd.FrameDelay = 0;
	rd.EnableCircularBuf = 1;
	rd.EnableSync = 0;
	rd.PointNum = 0;
	rd.EnableFrameCounter = 0;
	rd.FixedFrameStoreAddr = 0;
	status = XAxiVdma_DmaConfig(&vdma, XAXIVDMA_READ, &rd);
	if (status != XST_SUCCESS)
		return status;

	addr = buf;
	for (i = 0; i < VIDEO_SLOTS; i++) {
		wr.FrameStoreStartAddr[i] = addr;
		rd.FrameStoreStartAddr[i] = addr;
		addr += VIDEO_FRAME_BYTES;
	}
	status = XAxiVdma_DmaSetBufferAddr(&vdma, XAXIVDMA_WRITE, wr.FrameStoreStartAddr);
	if (status != XST_SUCCESS)
		return status;
	status = XAxiVdma_DmaSetBufferAddr(&vdma, XAXIVDMA_READ, rd.FrameStoreStartAddr);
	if (status != XST_SUCCESS)
		return status;

	status = XAxiVdma_DmaStart(&vdma, XAXIVDMA_WRITE);
	if (status != XST_SUCCESS)
		return status;
	status = XAxiVdma_DmaStart(&vdma, XAXIVDMA_READ);
	if (status != XST_SUCCESS)
		return status;

	xil_printf("vdma 0x%08x frames at 0x%08x\r\n", cfg->BaseAddress, buf);
	return XST_SUCCESS;
}

static void frame_vdma_status(void);
static void frame_vdma_rearm(u16 device_id, u32 base, u32 buf);

static void frame_vdma_init(void)
{
	u16 ids[3];
	u32 bases[3];
	int i;
	int status;

	ids[0] = XPAR_AXI_VDMA_0_DEVICE_ID;
	ids[1] = XPAR_AXI_VDMA_1_DEVICE_ID;
	ids[2] = XPAR_AXI_VDMA_2_DEVICE_ID;
	bases[0] = VDMA0_BASE;
	bases[1] = VDMA1_BASE;
	bases[2] = VDMA2_BASE;

	for (i = 0; i < 3; i++) {
		status = frame_vdma_one(ids[i], bases[i], LANE0_BASE + i * VIDEO_LANE_STRIDE);
		if (status != XST_SUCCESS)
			xil_printf("lane %d vdma init failed %d\r\n", i, status);
	}
	frame_vdma_status();
	for (i = 0; i < 3; i++)
		frame_vdma_rearm(ids[i], bases[i], LANE0_BASE + i * VIDEO_LANE_STRIDE);
	frame_vdma_status();
}

static const u32 vdma_bases[3] = { VDMA0_BASE, VDMA1_BASE, VDMA2_BASE };

static void frame_vdma_status(void)
{
	int i;

	xil_printf("vdma status\r\n");
	for (i = 0; i < 3; i++) {
		u32 mcr = Xil_In32(vdma_bases[i] + XAXIVDMA_CR_OFFSET);
		u32 msr = Xil_In32(vdma_bases[i] + XAXIVDMA_SR_OFFSET);
		u32 scr = Xil_In32(vdma_bases[i] + XAXIVDMA_RX_OFFSET + XAXIVDMA_CR_OFFSET);
		u32 ssr = Xil_In32(vdma_bases[i] + XAXIVDMA_RX_OFFSET + XAXIVDMA_SR_OFFSET);

		xil_printf("vdma%d mm2s cr %08x sr %08x halt %u idle %u err %03x s2mm cr %08x sr %08x halt %u idle %u err %03x\r\n",
			i, mcr, msr, msr & 1u, (msr >> 1) & 1u, (msr >> 4) & 0x1ffu,
			scr, ssr, ssr & 1u, (ssr >> 1) & 1u, (ssr >> 4) & 0x1ffu);
	}
}

static void frame_vdma_pulse_reset(u32 cr)
{
	int n;

	Xil_Out32(cr, XAXIVDMA_CR_RESET_MASK);
	for (n = 0; n < 1000000; n++) {
		if ((Xil_In32(cr) & XAXIVDMA_CR_RESET_MASK) == 0)
			break;
	}
}

static void frame_vdma_rearm(u16 device_id, u32 base, u32 buf)
{
	u32 cr = base + XAXIVDMA_RX_OFFSET + XAXIVDMA_CR_OFFSET;
	u32 sr = base + XAXIVDMA_RX_OFFSET + XAXIVDMA_SR_OFFSET;
	u32 stat = Xil_In32(sr);
	u32 err = stat & XAXIVDMA_SR_ERR_ALL_MASK;

	if (((stat & XAXIVDMA_SR_HALTED_MASK) == 0) && (err == 0))
		return;

	xil_printf("vdma 0x%08x s2mm rearm sr %08x\r\n", base, stat);
	if (err)
		Xil_Out32(sr, err);
	frame_vdma_pulse_reset(cr);
	frame_vdma_one(device_id, base, buf);
}

/* The first start can happen before the PCIe user clock is running.
 * Toggle both channels again once that clock has had time to come up. */
static void frame_vdma_restart_all(void)
{
	u16 ids[3] = {
		XPAR_AXI_VDMA_0_DEVICE_ID,
		XPAR_AXI_VDMA_1_DEVICE_ID,
		XPAR_AXI_VDMA_2_DEVICE_ID
	};
	int i;

	xil_printf("vdma restart after pcie clock\r\n");
	for (i = 0; i < 3; i++) {
		frame_vdma_pulse_reset(vdma_bases[i] + XAXIVDMA_CR_OFFSET);
		frame_vdma_pulse_reset(vdma_bases[i] + XAXIVDMA_RX_OFFSET + XAXIVDMA_CR_OFFSET);
		frame_vdma_one(ids[i], vdma_bases[i], LANE0_BASE + i * VIDEO_LANE_STRIDE);
	}
	frame_vdma_status();
}
#else
static void frame_vdma_init(void)
{
	xil_printf("vdma not in this BSP yet; export the platform after add_pcie3.tcl\r\n");
}
static void frame_vdma_status(void)
{
}
#endif
/* ------------------------------------------------------------ */
/*				Global Variables								*/
/* ------------------------------------------------------------ */

/*
 * Display Driver structs
 */

XIicPs ps_i2c0;
XGpioPs Gpio;

#define XCSIRXSS_DEVICE_ID	XPAR_CSISS_0_DEVICE_ID
XCsiSs CsiRxSs;


u32 InitializeCsiRxSs(void)
{
	u32 Status = 0;
	XCsiSs_Config *CsiRxSsCfgPtr = NULL;

	CsiRxSsCfgPtr = XCsiSs_LookupConfig(XCSIRXSS_DEVICE_ID);
	if (!CsiRxSsCfgPtr) {
		xil_printf("CSI2RxSs LookupCfg failed\r\n");
		return XST_FAILURE;
	}

	Status = XCsiSs_CfgInitialize(&CsiRxSs, CsiRxSsCfgPtr,
			CsiRxSsCfgPtr->BaseAddr);

	if (Status != XST_SUCCESS) {
		xil_printf("CsiRxSs Cfg init failed - %x\r\n", Status);
		return Status;
	}

	return XST_SUCCESS;
}

#define FSYNC_CTRL_BASE 0x80040000u
#define FSYNC_LINE_MAX 32

static char fsync_line[FSYNC_LINE_MAX];
static int fsync_line_len;
static int fsync_line_overflow;

static XTime fsync_edge_ticks;
static int fsync_have_edge;

static void fsync_print_stamp(u32 edges)
{
	XTime now;
	u32 enable;

	if (!fsync_have_edge || edges == 0) {
		xil_printf("d10_stamp absent\r\n");
		return;
	}
	enable = Xil_In32(FSYNC_CTRL_BASE + 0x00u) & 1u;
	XTime_GetTime(&now);
	xil_printf(
		"d10_stamp edge_ticks=%lu now_ticks=%lu counts_per_sec=%lu enable=%u edges=%u\r\n",
		(unsigned long)fsync_edge_ticks,
		(unsigned long)now,
		(unsigned long)COUNTS_PER_SECOND,
		enable,
		edges);
}

static void fsync_handle_line(void)
{
	fsync_line[fsync_line_len] = '\0';
	if (fsync_line_overflow) {
		xil_printf("unknown command\r\n");
	} else if (fsync_line_len == 0) {
		/* A bare CR/LF is not a command. */
	} else if (strcmp(fsync_line, "fsync_start") == 0) {
		Xil_Out32(FSYNC_CTRL_BASE + 0x00u, 1u);
		xil_printf("fsync started\r\n");
	} else if (strcmp(fsync_line, "fsync_stop") == 0) {
		Xil_Out32(FSYNC_CTRL_BASE + 0x00u, 0u);
		xil_printf("fsync stopped\r\n");
	} else if (strcmp(fsync_line, "phase") == 0) {
		fsync_print_stamp(fsync_have_edge ? 1u : 0u);
	} else {
		xil_printf("unknown command\r\n");
	}
	fsync_line_len = 0;
	fsync_line_overflow = 0;
}

static void fsync_poll_uart(void)
{
	while (XUartPs_IsReceiveData(XPAR_XUARTPS_0_BASEADDR)) {
		char c = (char)XUartPs_RecvByte(XPAR_XUARTPS_0_BASEADDR);

		if (c == '\r' || c == '\n') {
			if (c == '\n' && fsync_line_len == 0 && !fsync_line_overflow)
				continue;
			fsync_handle_line();
		} else if (fsync_line_len < FSYNC_LINE_MAX - 1) {
			fsync_line[fsync_line_len++] = c;
		} else {
			fsync_line_overflow = 1;
		}
	}
}

#define D10_PCIE_TIME_BASE 0x80050000u

/* Stays 0 until d10_pcie_time is in the bitstream. An AXI read of an
 * unmapped address hangs this bus. */
static const int d10_pcie_time_enable = 1;

static u64 d10_edge_gptp(u64 c0, u64 t0, u64 c1, u64 t1, u64 c_edge)
{
	u64 dc;
	u64 dt;
	s64 ticks;

	if (c1 <= c0 || t1 <= t0)
		return 0;
	dc = c1 - c0;
	dt = t1 - t0;
	ticks = (s64)c_edge - (s64)c1;
	if (ticks < 0)
		return t1 - (u64)(-ticks) * dt / dc;
	return t1 + (u64)ticks * dt / dc;
}

static u64 d10_pcie_load64(u32 offset)
{
	u32 low = Xil_In32(D10_PCIE_TIME_BASE + offset);
	u32 high = Xil_In32(D10_PCIE_TIME_BASE + offset + 4u);

	return ((u64)high << 32) | low;
}

static void d10_pcie_publish(void)
{
	u32 writes = Xil_In32(D10_PCIE_TIME_BASE + 0x2cu);
	u64 prev_c;
	u64 prev_t;
	u64 last_c;
	u64 last_t;
	u64 edge_c;
	u32 sequence;
	u64 gptp;

	if (writes < 2u)
		return;
	prev_c = d10_pcie_load64(0x10u);
	prev_t = d10_pcie_load64(0x18u);
	last_c = d10_pcie_load64(0x00u);
	last_t = d10_pcie_load64(0x08u);
	edge_c = d10_pcie_load64(0x20u);
	sequence = Xil_In32(D10_PCIE_TIME_BASE + 0x28u);
	gptp = d10_edge_gptp(prev_c, prev_t, last_c, last_t, edge_c);
	if (gptp == 0)
		return;
	Xil_Out32(D10_PCIE_TIME_BASE + 0x40u, 1u);
	Xil_Out32(D10_PCIE_TIME_BASE + 0x44u, sequence);
	Xil_Out32(D10_PCIE_TIME_BASE + 0x48u, (u32)gptp);
	Xil_Out32(D10_PCIE_TIME_BASE + 0x4cu, (u32)(gptp >> 32));
}

static void d10_pcie_print_latch(void)
{
	if (!d10_pcie_time_enable)
		return;
	xil_printf(
		"pcie_latch writes=%u accept=%u seq=%u last_c=%x %x last_t=%x %x prev_c=%x %x prev_t=%x %x edge_c=%x %x\r\n",
		Xil_In32(D10_PCIE_TIME_BASE + 0x2cu),
		Xil_In32(D10_PCIE_TIME_BASE + 0x30u),
		Xil_In32(D10_PCIE_TIME_BASE + 0x28u),
		Xil_In32(D10_PCIE_TIME_BASE + 0x04u),
		Xil_In32(D10_PCIE_TIME_BASE + 0x00u),
		Xil_In32(D10_PCIE_TIME_BASE + 0x0cu),
		Xil_In32(D10_PCIE_TIME_BASE + 0x08u),
		Xil_In32(D10_PCIE_TIME_BASE + 0x14u),
		Xil_In32(D10_PCIE_TIME_BASE + 0x10u),
		Xil_In32(D10_PCIE_TIME_BASE + 0x1cu),
		Xil_In32(D10_PCIE_TIME_BASE + 0x18u),
		Xil_In32(D10_PCIE_TIME_BASE + 0x24u),
		Xil_In32(D10_PCIE_TIME_BASE + 0x20u));
}

static void fsync_service(void)
{
	XTime next;
	XTime now;
	u32 edges_window = 0;

	XTime_GetTime(&next);
	next += 3ULL * COUNTS_PER_SECOND;
	for (;;) {
		u32 edges;

		fsync_poll_uart();
		if (d10_pcie_time_enable)
			d10_pcie_publish();
		edges = Xil_In32(FSYNC_CTRL_BASE + 0x04u);
		if (edges != 0) {
			XTime_GetTime(&fsync_edge_ticks);
			fsync_have_edge = 1;
			edges_window += edges;
		}
		XTime_GetTime(&now);
		if (now >= next) {
			if (edges_window != 0)
				fsync_print_stamp(edges_window);
			if (edges_window == 0)
				xil_printf("[error] fsync missing\r\n");
			else
				xil_printf("everything is ok\r\n");
			d10_pcie_print_latch();
			edges_window = 0;
			next += 3ULL * COUNTS_PER_SECOND;
			if (now >= next)
				next = now + 3ULL * COUNTS_PER_SECOND;
		}
	}
}

int main(void)
{

	int Status;
	int i ;

	Xil_DCacheDisable();
	Xil_ICacheDisable();
	xil_printf("build Nov 19 2026 - d10 stamp\r\n");

	i2c_init(&ps_i2c0, XPAR_XIICPS_0_DEVICE_ID,100000);
	
	/* Initialize CSIRXSS  */
	Status = InitializeCsiRxSs();
	if (Status != XST_SUCCESS) {
		xil_printf("CSI Rx Ss Init failed status = %x.\r\n", Status);
		return XST_FAILURE;
	}

	xil_printf("ch1!\r\n");
	frame_vdma_init();
	frame_vdma_status();
#if 1
	sleep(1);
		max_9296_init(&ps_i2c0);
		usleep(20000);
		xil_printf("max_9296_done!\r\n");
		max_717_init(&ps_i2c0);
		xil_printf("max_96717_done!");
		 //sersor_init(&ps_i2c0);
		 xil_printf("sersor_init_done!\r\n");
		 usleep(20000);
		  max_9296_mipien(&ps_i2c0);
		  max_9296_sec_init(&ps_i2c0);
		  max_717_init(&ps_i2c0);
		  max_9296_mipien(&ps_i2c0);
		  xil_printf("max_9296_mipien!\r\n");
		  sleep(2);
		  frame_vdma_restart_all();


			usleep(200000);
			MAX9296_rdid(&ps_i2c0);
			usleep(100);
			MAX717_rdid(&ps_i2c0);
			//senser_rdid(&ps_i2c0);
			xil_printf("gmsl_debug_loop_start!\r\n");
			fsync_service();
#endif
	return 0;
}


