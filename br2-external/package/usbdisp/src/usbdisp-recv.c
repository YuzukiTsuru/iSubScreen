// SPDX-License-Identifier: MIT
// xfz1986 USB display device-side receiver for Hoolock/iPhone 7.
// Framing follows CherryUSB's usbd_display: a USB bulk transfer's short
// packet delimits a frame. JPEG is decoded by libjpeg-turbo straight into
// the framebuffer; no compositor in between.

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <linux/fb.h>
#include <linux/usb/ch9.h>
#include <linux/usb/functionfs.h>
#include <endian.h>
#include <turbojpeg.h>

#define UDISP_TYPE_RGB565 0
#define UDISP_TYPE_RGB888 1
#define UDISP_TYPE_YUV420 2
#define UDISP_TYPE_JPG    3

#define EP_MPS 512
#define READ_CHUNK 16384
#define URB_BUF_SIZE (8u * 1024 * 1024)

struct udisp_frame_header {
	uint16_t crc16;
	uint8_t type;
	uint8_t cmd;
	uint16_t x;
	uint16_t y;
	uint16_t width;
	uint16_t height;
	uint32_t frame_id:10;
	uint32_t payload_total:22;
} __attribute__((packed));

/* ------------------------------------------------------------------ */
/* Framebuffer                                                         */

struct fbdev {
	int fd;
	struct fb_var_screeninfo var;
	struct fb_fix_screeninfo fix;
	uint8_t *mem;
	size_t len;
	int bpp;
};

static struct fbdev fb;
static int show_frames = 1;
static uint8_t *urb_buf;
static size_t urb_len;
static int ignore_urb = 1;

static uint32_t scale8(uint8_t c, uint32_t len)
{
	if (!len)
		return 0;
	if (len >= 8)
		return (uint32_t)c << (len - 8);
	return (uint32_t)c >> (8 - len);
}

static uint32_t pack_pixel(const struct fb_var_screeninfo *v, uint8_t r,
			   uint8_t g, uint8_t b)
{
	return (scale8(r, v->red.length) << v->red.offset) |
	       (scale8(g, v->green.length) << v->green.offset) |
	       (scale8(b, v->blue.length) << v->blue.offset);
}

static void put_pixel(int x, int y, uint32_t c)
{
	uint8_t *p;

	if (!fb.mem)
		return;
	if (x < 0 || y < 0 || x >= (int)fb.var.xres || y >= (int)fb.var.yres)
		return;
	p = fb.mem + (size_t)y * fb.fix.line_length +
	    (size_t)x * (fb.bpp / 8);
	if (fb.bpp == 32)
		*(uint32_t *)p = c;
	else if (fb.bpp == 16)
		*(uint16_t *)p = (uint16_t)c;
}

static void fill_rect(int x, int y, int w, int h, uint8_t r, uint8_t g,
		      uint8_t b)
{
	uint32_t c = pack_pixel(&fb.var, r, g, b);
	int i, j;

	for (j = 0; j < h; j++)
		for (i = 0; i < w; i++)
			put_pixel(x + i, y + j, c);
}

static void fb_open(const char *path)
{
	fb.fd = open(path, O_RDWR);
	if (fb.fd < 0) {
		perror(path);
		return;
	}
	if (ioctl(fb.fd, FBIOGET_VSCREENINFO, &fb.var) < 0 ||
	    ioctl(fb.fd, FBIOGET_FSCREENINFO, &fb.fix) < 0) {
		perror("fb ioctl");
		return;
	}
	fb.bpp = fb.var.bits_per_pixel;
	fb.len = fb.fix.smem_len;
	fb.mem = mmap(NULL, fb.len, PROT_READ | PROT_WRITE, MAP_SHARED,
		      fb.fd, 0);
	if (fb.mem == MAP_FAILED) {
		perror("mmap fb");
		fb.mem = NULL;
		return;
	}
	fprintf(stderr,
		"fb: %ux%u bpp=%d stride=%u len=%zu r=%u/%u g=%u/%u b=%u/%u\n",
		fb.var.xres, fb.var.yres, fb.bpp, fb.fix.line_length, fb.len,
		fb.var.red.offset, fb.var.red.length,
		fb.var.green.offset, fb.var.green.length,
		fb.var.blue.offset, fb.var.blue.length);
	fill_rect(0, 0, fb.var.xres, fb.var.yres, 0x30, 0x30, 0x30);
}

static int fb_is_bgrx(void)
{
	return fb.bpp == 32 && fb.var.red.offset == 16 &&
	       fb.var.green.offset == 8 && fb.var.blue.offset == 0;
}

static int fb_is_rgbx(void)
{
	return fb.bpp == 32 && fb.var.red.offset == 0 &&
	       fb.var.green.offset == 8 && fb.var.blue.offset == 16;
}

/* ------------------------------------------------------------------ */
/* Frame drawing                                                       */

static void blit_rgb(const uint8_t *rgb, int dx, int dy, int w, int h)
{
	int x, y;

	for (y = 0; y < h; y++) {
		const uint8_t *row = rgb + (size_t)y * w * 3;

		if (fb_is_bgrx() && fb.fix.line_length >= (uint32_t)(dx + w) * 4) {
			uint32_t *d = (uint32_t *)(fb.mem +
				(size_t)(dy + y) * fb.fix.line_length +
				(size_t)dx * 4);
			for (x = 0; x < w; x++) {
				const uint8_t *p = row + x * 3;
				*d++ = 0xff000000u | ((uint32_t)p[0] << 16) |
				       ((uint32_t)p[1] << 8) | p[2];
			}
			continue;
		}
		if (fb_is_rgbx() && fb.fix.line_length >= (uint32_t)(dx + w) * 4) {
			uint32_t *d = (uint32_t *)(fb.mem +
				(size_t)(dy + y) * fb.fix.line_length +
				(size_t)dx * 4);
			for (x = 0; x < w; x++) {
				const uint8_t *p = row + x * 3;
				*d++ = 0xff000000u | ((uint32_t)p[2] << 16) |
				       ((uint32_t)p[1] << 8) | p[0];
			}
			continue;
		}
		for (x = 0; x < w; x++) {
			const uint8_t *p = row + x * 3;
			put_pixel(dx + x, dy + y,
				  pack_pixel(&fb.var, p[0], p[1], p[2]));
		}
	}
}

static void blit_rgb565(const uint8_t *payload, int dx, int dy, int w, int h)
{
	const uint16_t *src = (const uint16_t *)payload;
	int x, y;

	for (y = 0; y < h; y++) {
		if (fb_is_bgrx() && fb.fix.line_length >= (uint32_t)(dx + w) * 4) {
			uint32_t *d = (uint32_t *)(fb.mem +
				(size_t)(dy + y) * fb.fix.line_length +
				(size_t)dx * 4);
			const uint16_t *s = src + (size_t)y * w;
			for (x = 0; x < w; x++) {
				uint16_t c = s[x];
				uint8_t r = ((c >> 11) & 0x1f) * 255 / 31;
				uint8_t g = ((c >> 5) & 0x3f) * 255 / 63;
				uint8_t b = (c & 0x1f) * 255 / 31;
				*d++ = 0xff000000u | ((uint32_t)r << 16) |
				       ((uint32_t)g << 8) | b;
			}
			continue;
		}
		for (x = 0; x < w; x++) {
			uint16_t c = src[(size_t)y * w + x];
			uint8_t r = ((c >> 11) & 0x1f) * 255 / 31;
			uint8_t g = ((c >> 5) & 0x3f) * 255 / 63;
			uint8_t b = (c & 0x1f) * 255 / 31;
			put_pixel(dx + x, dy + y,
				  pack_pixel(&fb.var, r, g, b));
		}
	}
}

static int show_jpeg(const uint8_t *jpg, size_t len, int dx, int dy)
{
	static tjhandle tj;
	int jw = 0, jh = 0, subsamp = 0, cs = 0;
	int fmt;

	if (!tj)
		tj = tjInitDecompress();
	if (!tj) {
		fprintf(stderr, "tj init failed\n");
		return -1;
	}
	if (tjDecompressHeader3(tj, jpg, len, &jw, &jh, &subsamp, &cs) < 0) {
		fprintf(stderr, "jpeg header failed: %s\n", tjGetErrorStr());
		return -1;
	}

	if (fb_is_bgrx())
		fmt = TJPF_BGRX;
	else if (fb_is_rgbx())
		fmt = TJPF_RGBX;
	else
		fmt = TJPF_RGB;

	if (fmt != TJPF_RGB && dx + jw <= (int)fb.var.xres &&
	    dy + jh <= (int)fb.var.yres) {
		uint8_t *dst = fb.mem + (size_t)dy * fb.fix.line_length +
			       (size_t)dx * (fb.bpp / 8);

		if (tjDecompress2(tj, jpg, len, dst, jw, fb.fix.line_length,
				  jh, fmt, TJFLAG_FASTDCT) == 0)
			return 0;
		fprintf(stderr, "jpeg direct failed: %s\n", tjGetErrorStr());
	}

	{
		uint8_t *rgb = malloc((size_t)jw * jh * 3);

		if (!rgb)
			return -1;
		if (tjDecompress2(tj, jpg, len, rgb, jw, 0, jh, TJPF_RGB,
				  TJFLAG_FASTDCT) < 0) {
			fprintf(stderr, "jpeg decode failed: %s\n",
				tjGetErrorStr());
			free(rgb);
			return -1;
		}
		blit_rgb(rgb, dx, dy, jw, jh);
		free(rgb);
	}
	return 0;
}

/* ------------------------------------------------------------------ */
/* FunctionFS descriptors                                              */

struct ffs_descs {
	struct usb_functionfs_descs_head_v2 header;
	uint32_t fs_count;
	uint32_t hs_count;
	struct usb_interface_descriptor fs_intf;
	struct usb_endpoint_descriptor_no_audio fs_ep_out;
	struct usb_endpoint_descriptor_no_audio fs_ep_in;
	struct usb_interface_descriptor hs_intf;
	struct usb_endpoint_descriptor_no_audio hs_ep_out;
	struct usb_endpoint_descriptor_no_audio hs_ep_in;
} __attribute__((packed));

struct ffs_strings {
	struct usb_functionfs_strings_head header;
} __attribute__((packed));

static const struct ffs_strings strings = {
	.header = {
		.magic = FUNCTIONFS_STRINGS_MAGIC,
		.length = sizeof(struct ffs_strings),
		.str_count = 0,
		.lang_count = 0,
	},
};

static const struct ffs_descs descs = {
	.header = {
		.magic = FUNCTIONFS_DESCRIPTORS_MAGIC_V2,
		.length = sizeof(struct ffs_descs),
		.flags = FUNCTIONFS_HAS_FS_DESC | FUNCTIONFS_HAS_HS_DESC,
	},
	.fs_count = 3,
	.hs_count = 3,
	.fs_intf = {
		.bLength = USB_DT_INTERFACE_SIZE,
		.bDescriptorType = USB_DT_INTERFACE,
		.bInterfaceNumber = 0,
		.bAlternateSetting = 0,
		.bNumEndpoints = 2,
		.bInterfaceClass = USB_CLASS_VENDOR_SPEC,
		.bInterfaceSubClass = 0,
		.bInterfaceProtocol = 0,
		.iInterface = 0,
	},
	.fs_ep_out = {
		.bLength = USB_DT_ENDPOINT_SIZE,
		.bDescriptorType = USB_DT_ENDPOINT,
		.bEndpointAddress = USB_DIR_OUT | 1,
		.bmAttributes = USB_ENDPOINT_XFER_BULK,
		.wMaxPacketSize = 64,
		.bInterval = 0,
	},
	.fs_ep_in = {
		.bLength = USB_DT_ENDPOINT_SIZE,
		.bDescriptorType = USB_DT_ENDPOINT,
		.bEndpointAddress = USB_DIR_IN | 1,
		.bmAttributes = USB_ENDPOINT_XFER_BULK,
		.wMaxPacketSize = 64,
		.bInterval = 0,
	},
	.hs_intf = {
		.bLength = USB_DT_INTERFACE_SIZE,
		.bDescriptorType = USB_DT_INTERFACE,
		.bInterfaceNumber = 0,
		.bAlternateSetting = 0,
		.bNumEndpoints = 2,
		.bInterfaceClass = USB_CLASS_VENDOR_SPEC,
		.bInterfaceSubClass = 0,
		.bInterfaceProtocol = 0,
		.iInterface = 0,
	},
	.hs_ep_out = {
		.bLength = USB_DT_ENDPOINT_SIZE,
		.bDescriptorType = USB_DT_ENDPOINT,
		.bEndpointAddress = USB_DIR_OUT | 1,
		.bmAttributes = USB_ENDPOINT_XFER_BULK,
		.wMaxPacketSize = 512,
		.bInterval = 0,
	},
	.hs_ep_in = {
		.bLength = USB_DT_ENDPOINT_SIZE,
		.bDescriptorType = USB_DT_ENDPOINT,
		.bEndpointAddress = USB_DIR_IN | 1,
		.bmAttributes = USB_ENDPOINT_XFER_BULK,
		.wMaxPacketSize = 512,
		.bInterval = 0,
	},
};

/* ------------------------------------------------------------------ */
/* Frame handling                                                      */

static void save_bad_frame(const struct udisp_frame_header *h,
			   const uint8_t *payload, size_t len)
{
	int fd = open("/tmp/badframe.bin", O_CREAT | O_WRONLY | O_TRUNC, 0644);

	if (fd < 0)
		return;
	write(fd, h, sizeof(*h));
	if (len > 65536)
		len = 65536;
	write(fd, payload, len);
	close(fd);
}

static int valid_type(uint8_t type)
{
	return type == UDISP_TYPE_RGB565 || type == UDISP_TYPE_RGB888 ||
	       type == UDISP_TYPE_YUV420 || type == UDISP_TYPE_JPG ||
	       type == 0xff;
}

static void handle_frame(const struct udisp_frame_header *h,
			 const uint8_t *payload, size_t len)
{
	static unsigned count;

	count++;
	if (count <= 20)
		fprintf(stderr, "frame %u type=%u %ux%u x=%u y=%u len=%u\n",
			count, h->type, h->width, h->height, h->x, h->y,
			h->payload_total);

	if (!show_frames)
		return;

	switch (h->type) {
	case UDISP_TYPE_JPG:
		if (show_jpeg(payload, len, h->x, h->y) < 0) {
			save_bad_frame(h, payload, len);
			fill_rect(0, 0, 32, 32, 0xff, 0xff, 0x00);
		}
		break;
	case UDISP_TYPE_RGB888:
		if (len >= (size_t)h->width * h->height * 3)
			blit_rgb(payload, h->x, h->y, h->width, h->height);
		break;
	case UDISP_TYPE_RGB565:
		if (len >= (size_t)h->width * h->height * 2)
			blit_rgb565(payload, h->x, h->y, h->width, h->height);
		break;
	default:
		fill_rect(0, 0, 32, 32, 0xff, 0xff, 0x00);
		break;
	}
}

/*
 * One USB bulk transfer carries one frame (plus any padding the host put
 * after payload_total). The transfer's short packet is the frame boundary.
 * A boundary can contain more than one frame when the host did not send a
 * ZLP, so walk forward while the next header is plausible.
 */
static void process_urb(const uint8_t *p, size_t len)
{
	size_t off = 0;
	static unsigned logged;

	while (len - off >= sizeof(struct udisp_frame_header)) {
		const struct udisp_frame_header *h =
			(const void *)(p + off);
		size_t total;

		if (!valid_type(h->type)) {
			fprintf(stderr, "urb bad type %u at %zu\n",
				h->type, off);
			break;
		}
		if (h->payload_total > len - off - sizeof(*h)) {
			fprintf(stderr, "urb trunc %u/%zu\n",
				h->payload_total, len - off - sizeof(*h));
			break;
		}
		if (h->type == UDISP_TYPE_JPG && h->payload_total >= 2 &&
		    (p[off + sizeof(*h)] != 0xff ||
		     p[off + sizeof(*h) + 1] != 0xd8)) {
			fprintf(stderr, "urb bad jpeg so at %zu\n", off);
			break;
		}
		if (logged < 100) {
			fprintf(stderr,
				"urb len=%zu off=%zu type=%u %ux%u payload=%u\n",
				len, off, h->type, h->width, h->height,
				h->payload_total);
			logged++;
		}
		if (h->type != 0xff &&
		    !(h->width == 0 && h->height == 0 &&
		      h->payload_total == 0))
			handle_frame(h, p + off + sizeof(*h),
				     h->payload_total);

		total = sizeof(*h) + h->payload_total;
		off += total;
	}
}

static void handle_ep0(int ep0, int *ep1, const char *ffs)
{
	struct usb_functionfs_event ev;
	ssize_t n;
	char path[256];

	n = read(ep0, &ev, sizeof(ev));
	if (n < 0) {
		if (errno != EINTR)
			perror("read ep0");
		return;
	}
	if (n != sizeof(ev))
		return;

	switch (ev.type) {
	case FUNCTIONFS_ENABLE:
		if (*ep1 >= 0) {
			close(*ep1);
			*ep1 = -1;
		}
		urb_len = 0;
		ignore_urb = 1;
		snprintf(path, sizeof(path), "%s/ep1", ffs);
		*ep1 = open(path, O_RDWR);
		if (*ep1 < 0)
			perror(path);
		else
			fprintf(stderr, "ep1 opened\n");
		break;
	case FUNCTIONFS_DISABLE:
		if (*ep1 >= 0) {
			close(*ep1);
			*ep1 = -1;
			fprintf(stderr, "ep1 closed\n");
		}
		urb_len = 0;
		ignore_urb = 1;
		break;
	case FUNCTIONFS_SETUP:
		fprintf(stderr, "setup: %02x/%02x\n",
			ev.u.setup.bRequestType, ev.u.setup.bRequest);
		break;
	default:
		break;
	}
}

static int handle_data(int ep1)
{
	static uint8_t chunk[READ_CHUNK];
	ssize_t n;
	int boundary;

	n = read(ep1, chunk, sizeof(chunk));
	if (n < 0) {
		if (errno != EINTR) {
			perror("read ep1");
			return -1;
		}
		return 0;
	}

	boundary = (n == 0) || ((n % EP_MPS) != 0);

	if (ignore_urb) {
		if (boundary) {
			ignore_urb = 0;
			urb_len = 0;
			fprintf(stderr, "synced, dropped first urb\n");
		}
		return 0;
	}

	if (urb_len + (size_t)n > URB_BUF_SIZE) {
		fprintf(stderr, "urb overflow\n");
		urb_len = 0;
		ignore_urb = 1;
		return 0;
	}
	if (n > 0) {
		memcpy(urb_buf + urb_len, chunk, (size_t)n);
		urb_len += (size_t)n;
	}
	if (boundary) {
		process_urb(urb_buf, urb_len);
		urb_len = 0;
	}
	return 0;
}

int main(int argc, char **argv)
{
	const char *ffs = argc > 1 ? argv[1] : "/dev/usb-ffs/display";
	const char *fbpath = argc > 2 ? argv[2] : "/dev/fb0";
	char path[256];
	int ep0, ep1 = -1;
	int mfd;

	if (argc > 3 && !strcmp(argv[3], "noimage"))
		show_frames = 0;

	urb_buf = malloc(URB_BUF_SIZE);
	if (!urb_buf) {
		perror("malloc");
		return 1;
	}

	fb_open(fbpath);
	if (!fb.mem)
		fprintf(stderr, "fb unavailable, will retry\n");

	snprintf(path, sizeof(path), "%s/ep0", ffs);
	ep0 = open(path, O_RDWR);
	if (ep0 < 0) {
		perror(path);
		return 1;
	}

	if (write(ep0, &descs, sizeof(descs)) != (ssize_t)sizeof(descs)) {
		perror("write ffs descriptors");
		return 1;
	}
	fprintf(stderr, "functionfs descriptors written\n");

	if (write(ep0, &strings, sizeof(strings)) != (ssize_t)sizeof(strings)) {
		perror("write ffs strings");
		return 1;
	}
	fprintf(stderr, "functionfs strings written\n");

	mfd = open("/tmp/usbdisp-ready", O_CREAT | O_WRONLY | O_TRUNC, 0644);
	if (mfd >= 0)
		close(mfd);

	for (;;) {
		struct pollfd pfd[2];
		int nfds = 1;

		pfd[0].fd = ep0;
		pfd[0].events = POLLIN;
		if (ep1 >= 0) {
			pfd[1].fd = ep1;
			pfd[1].events = POLLIN;
			nfds = 2;
		}

		if (poll(pfd, nfds, 1000) < 0) {
			if (errno == EINTR)
				continue;
			perror("poll");
			break;
		}

		if (pfd[0].revents & POLLIN)
			handle_ep0(ep0, &ep1, ffs);
		if (ep1 >= 0 && (pfd[1].revents & POLLIN)) {
			if (handle_data(ep1) < 0) {
				close(ep1);
				ep1 = -1;
				urb_len = 0;
				ignore_urb = 1;
			}
		}
		if (ep1 >= 0 &&
		    (pfd[1].revents & (POLLERR | POLLHUP | POLLNVAL))) {
			close(ep1);
			ep1 = -1;
			urb_len = 0;
			ignore_urb = 1;
		}
	}

	return 0;
}
