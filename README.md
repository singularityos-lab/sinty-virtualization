# Sinty Virtualization

The virtual machine monitor of Sinty OS. It runs a guest on KVM, on x86_64 and
arm64 hosts, with the same small set of devices on both, and shows the guest
screen in a Wayland window. Every device is its own except the network card and
the tablet, which are virtio ones.

## Status

In development. Each vCPU runs on its own thread, one per
host processor unless `--processors` says otherwise. Guest memory is mapped
without a reservation and filled as the guest touches it, but memory the guest
frees is not given back to the host yet. An arm64 guest boots
with its disk, the Sinty input device and its clock.

## Devices

Both architectures share one memory map: RAM from 0 up to 3 GiB and from
4 GiB on, devices in between.

- 16550 serial port, used as the guest console: COM1 on x86_64, memory at
  0xf0000000 on arm64
- the Sinty input device in PCI slot 2: a direct multi-touch screen and a
  keyboard. The guest kernel needs `CONFIG_INPUT_SINTY`. The window's left
  button and the control directory's `press` and `release` become contacts,
  and keys go to its keyboard. Always present on arm64, with
  `--sinty-input` on x86_64
- the Sinty audio device in PCI slot 3: a playback and a capture stream of
  16-bit stereo samples at 48 kHz. The guest kernel needs
  `CONFIG_SND_SINTY_AUDIO`. What the guest plays goes to the session's
  sound server (PulseAudio or pipewire-pulse, sink from `PULSE_SINK`),
  unless `--no-sound` is given; with `--control DIR` it is also kept in
  `DIR/playback.raw`. The capture stream records silence for now
- a virtio network card in PCI slot 7, with `--network`. The guest kernel needs
  `CONFIG_VIRTIO_PCI` and `CONFIG_VIRTIO_NET`. The monitor gives the guest the
  address 10.0.2.15 by DHCP and carries its TCP and UDP connections over
  ordinary sockets of the host, so it needs no rights there. The guest cannot
  reach services that listen only on the host itself, and nothing outside can open a connection to
  the guest. IPv4 only
- a virtio tablet in PCI slot 8, with `--tablet`: the pointer of a guest that
  lacks the driver of the Sinty input device follows the host's. The guest
  kernel needs `CONFIG_VIRTIO_PCI` and `CONFIG_VIRTIO_INPUT`
- linear framebuffer, shown in a Wayland window; only the rows the guest wrote
  since the last frame are copied
- PCI host bridge, reached through ports 0xcf8 and 0xcfc on x86_64 and as
  ECAM at 0xf1000000 on arm64, and an NVMe controller with up to two namespaces backed by
  host files: `--disk FILE` is read-only, `--data FILE` is writable and is
  created sparse when missing. Writes of zeros, Write Zeroes and deallocate
  commands punch holes in the host file, so it holds only what the guest
  keeps

On x86_64 only:

- i8042 keyboard controller with a PS/2 keyboard, used when the Sinty input
  device is not asked for
- CMOS real time clock
- VMware backdoor absolute pointer
- in-kernel local APICs, I/O APIC and PIT, described to the guest by an MP table

On arm64 only:

- PL031 real time clock at 0xf0001000, reading the host's clock
- in-kernel GICv3 with its distributor at 0xf2000000 and redistributors from
  0xf2100000, the architected timer and PSCI 0.2; the monitor writes the
  device tree that describes them

## Components

- `virtualization/`: the monitor as a library. `Run` takes a `Config` (kernel,
  initial ramdisk, command line and files, memory, vCPUs, screen, disks,
  devices) and runs the machine until the guest powers off
- `sinty-virtualization/`: the command line tool, which turns its options into
  a `Config`
- `sinty-virtualization-probe/`: a Wayland client that takes screenshots and
  moves the pointer through wlroots protocols, for testing the window on a
  running compositor

## Usage

```sh
sinty-virtualization --kernel bzImage --initrd initrd.img \
    --append "console=ttyS0" --memory 2048 --window
```

The kernel is a bzImage on x86_64 and an Image on arm64.
`--file GUEST=HOST` appends a host file to the initrd at the guest path.
`--size WIDTHxHEIGHT` sets the screen size. `--control DIR` lets other programs
drive the guest: a file named `request` in DIR asks for a screen dump in
`DIR/latest.png`, and a file named `input` holds lines run every quarter of a
second: `move X Y`, `press X Y`, `release X Y`, `key CODE` with a Linux key code,
`power-off`, and `wait`. With `--control` and no `--window` the guest still gets a screen,
so screen dumps work on machines without a display. `--pixel-order xbgr`
describes the framebuffer to the guest with red in the low byte; the default
is `xrgb`.
`--heads SOCKET` hands the heads of the display, one per app, to the program
that connects to the Unix socket SOCKET instead of opening windows for them.

### Heads

`--heads SOCKET` gives each app of the guest a window of its own. The program
that connects to SOCKET receives every head the guest's display plugs in and
opens a window for it. Every record is eight little-endian 32-bit words, the
kind and the head first.

When the host has `/dev/udmabuf`, the window shows the guest's own buffers:
the monitor turns each guest buffer into a dma-buf, sends it once with an id,
and for every commit sends the planes of the head, bottom first, by id and
position. The window answers when it shows a commit and no longer reads the
buffers of the one before; only then does the guest's commit complete, so the
guest never draws into a buffer the window still shows. Without
`/dev/udmabuf` the monitor draws each head into a memory file with two
frames and says which frame to show.

The window sends back pointer, wheel and key input, asks to close the app
when it is closed and to resize the guest's display when it is resized. The
program can ask the guest to launch an app by name, to install a file it
passes, which the monitor copies into a disk the guest can only read, and
to follow the host's accent color and light or dark scheme, and to close
its apps and restart, which ends the monitor with status 0. The guest
hears the host's microphone only after the program allows it.

[Sinty Android](https://github.com/singularityos-lab/sinty-android) runs
Android apps this way.

## Build

Foundation SDK 1.2.1. The monitor needs `/dev/kvm`.

```sh
foundation build . -o build
```

## License

GPL-3.0-only, see [LICENSE](LICENSE). Contributions under the [CLA](CLA.md).

## Use of Generative AI

Maintainers may use generative AI tools as assistants while working on Sinty
Virtualization. Non-trivial assisted commits disclose the tool, model, and scope
of the work.

AI tools may assist with code comments, documentation, repetitive code, and issue triage. Maintainers make project decisions and review every assisted change before it is merged.

Use these trailers for non-trivial assisted commits:

```plain
Assisted-by: <tool>:<model-version>
AI-Scope: <what the tool generated and the prompt or a short prompt summary>
```

Single-line completions, renames, and formatting changes do not need trailers.

Coding agents must also follow [AGENTS.md](AGENTS.md) before changing files,
creating commits, or opening pull requests.
