# USB frame protocol

The device is `303a:2986`, interface 0, class `0xff`, with one bulk OUT and one
bulk IN endpoint. The host only writes to bulk OUT; the IN endpoint carries no
data yet.

## Header

16 bytes, packed, little-endian:

```c
struct udisp_frame_header {
    uint16_t crc16;
    uint8_t  type;
    uint8_t  cmd;
    uint16_t x;
    uint16_t y;
    uint16_t width;
    uint16_t height;
    uint32_t frame_id:10;
    uint32_t payload_total:22;
} __attribute__((packed));
```

| Offset | Field | Meaning |
|---|---|---|
| 0 | `crc16` | Not validated by the receiver; hosts send 0 |
| 2 | `type` | 0=RGB565, 1=RGB888, 2=YUV420 (unimplemented), 3=JPEG, 0xff=ZLP |
| 3 | `cmd` | Unused |
| 4 | `x`, `y` | Top-left corner, normally 0 |
| 8 | `width`, `height` | Frame size; zero for an empty frame |
| 12 | `frame_id` | Low 10 bits; incremented by the host |
| 12 | `payload_total` | High 22 bits; payload length, max 4194303 |

`payload_total` describes only the valid payload. It excludes the 16-byte
header and any padding the host adds to the end of the URB.

## Product string

S99 writes:

```
iphoneudisp0_R750x1334_Ejpg4_Fps30_Bl4000
```

The host driver parses:

- `R<w>x<h>`: resolution, 750x1334 here
- `Ejpg<q>`: JPEG quality, 4 here
- `Fps<n>`: target frame rate, 30 here
- `Bl<n>`: host buffer limit, 4000 here

Change the `PRODUCT` variable in S99 when changing resolution or encoding,
otherwise the host may keep encoding for the old size.

## Framing

The receiver splits URBs by USB short packets, not by `payload_total`:

- Each `read(ep1)` returns up to 16 KiB.
- `n == 0` or `n % 512 != 0` marks the end of the URB and the end of a frame.
- The first URB after ENABLE is discarded until a short packet is seen.
- One boundary can contain several frames; `process_urb()` keeps walking.
- Padding after the payload is ignored.

When sending:

1. Put the 16-byte header and payload in one bulk transfer.
2. End the transfer with a short packet (length not a multiple of 512), or send
   a ZLP afterwards.
3. If the transfer length is exactly a multiple of 512, the receiver waits for
   the next short packet, adding one frame of latency.
4. After connect/ENABLE, send one frame to synchronize before sending the real
   picture. `udisp-send` sends twice by default for this reason.

A JPEG payload must start with `ff d8`; otherwise `process_urb()` stops at that
offset. Empty frames (`width=height=payload_total=0`) and `0xff` ZLP headers
are ignored.

## Types

| type | Format | Payload |
|---|---|---|
| 0 | RGB565 | `width * height * 2` bytes, little-endian |
| 1 | RGB888 | `width * height * 3` bytes, R/G/B |
| 2 | YUV420 | Not implemented |
| 3 | JPEG | Complete JPEG starting with SOI `ff d8` |
| 0xff | ZLP | No payload; used only as a boundary |

The device writes pixels using the framebuffer's channel offsets and lengths.
JPEG is decoded into `TJPF_BGRX`/`TJPF_RGBX`; RGB565 and RGB888 use direct
blits.

## Test sender

```bash
sudo host/udisp-send                  # RGB565 bars, twice
sudo host/udisp-send empty            # bars plus one empty frame
sudo host/udisp-send /tmp/test750.jpg # JPEG
```

`udisp-send` proves that the device-side receive and display path works. It
does not reproduce every URB pattern of the Windows driver; use a Windows host
for that.
