# Sinty Virtualization

The virtual machine monitor of Sinty OS. It runs a guest on KVM, on x86_64 and
arm64 hosts, with the same small set of devices on both, and shows the guest
screen in a Wayland window. There are no virtio devices.

## Status

In development. Each vCPU runs on its own thread, one per
host processor unless `--processors` says otherwise. Guest memory is mapped
without a reservation and filled as the guest touches it, but memory the guest
frees is not given back to the host yet. The Android-x86 9.0 guest boots to its
launcher and runs apps with keyboard and pointer input. An arm64 guest boots
with its disk, the Sinty input device and its clock.
Separate windows for guest apps are not implemented yet.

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
- `sinty-composer/` and `sinty-tasks/`: the guest's display composer and task
  bridge for LineageOS
- `androidpackage/`: reads and writes Android packages without the SDK:
  binary manifests, resource tables and aligned archives
- `apksign/`: signs Android packages with APK Signature Scheme v2
- `sinty-overlay/`: builds and signs a static resource overlay
- `sinty-apk/`: prints the package, label and icon of an Android package
- `sinty-windows/`: the host program that shows each Android app in a
  Singularity window
- `guest/android-x86/`: the patched Android-x86 init and the script that boots
  Android-x86 in the monitor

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
and `wait`. With `--control` and no `--window` the guest still gets a screen,
so screen dumps work on machines without a display. `--pixel-order xbgr`
describes the framebuffer to the guest with red in the low byte, the order
Android's composer renders in; the default is `xrgb`.
`--heads SOCKET` hands the heads of the display, one per app, to the program
that connects to the Unix socket SOCKET instead of opening windows for them.

### Android-x86

Extract `kernel`, `initrd.img`, `ramdisk.img` and `system.sfs` from the
Android-x86 9.0-r2 x86_64 ISO into a directory. APK files in its `apps/`
subdirectory are copied to `/data/local/tmp` in the guest at boot, ready for
`pm install`. `system.sfs` is the first disk; DATA is the second, formatted as
ext4 on first boot and mounted as `/data` with discard.

```sh
guest/android-x86/run.sh build/sinty-virtualization IMAGES DATA
```

### LineageOS

IMAGES holds `kernel` (a guest kernel built with `board/vm` of the OS
repository), `initrd.img` and `system.disk`, the partitioned disk with the
system, system_ext, product, vendor, odm, vendor_dlkm and system_dlkm
partitions. `guest/lineage/adapt.sh IMAGES` labels the microVM's NVMe block
devices in the vendor file contexts, stops the vendor module loader, since
the guest kernel has no modules, and withdraws the Bluetooth features the
microVM does not provide. Run it once. DATA is the second disk, holding
metadata and userdata.

`sinty-composer` is the guest's display composer, an
`android.hardware.graphics.composer3` service. It puts each layer that fits
on a plane of the Sinty display device, which the monitor blends, and leaves
the rest to SurfaceFlinger. Given its binary with `--composer`, `adapt.sh`
installs it in place of the vendor composer.

`sinty-tasks` connects Android's tasks to host windows. It reports each task
that opens, comes forward or closes over the display's task channel, and
launches each app the monitor asks for on a display of its own. Given its
binary with `--tasks`, `adapt.sh` installs it in system_ext with its SELinux
policy. The Sinty display has a head for every app: the composer shows head n
as Android display n, plugged in when the app opens and unplugged when its
last task closes, and each head has its own touchscreen. With `--window` the
monitor opens a window for each head; with `--heads` it passes the heads to
`sinty-windows`. Both guest binaries are linked statically, since the guest
has no glibc.

`--graphics SOCKET` adds the Sinty pipe, a PCI device whose sixteen channels
reach the Vulkan renderer listening on the Unix socket SOCKET, such as
virglrenderer's `virgl_test_server --venus`. Memory the renderer hands out is
placed in the device's second BAR and reaches guest programs as dma-bufs, so
it is never copied. The guest kernel needs `CONFIG_SINTY_PIPE`. `sinty-gpu`
is the guest's end: it listens on `/dev/socket/sinty_gpu`, where Mesa's
Venus driver connects with its vtest transport, and carries each client over
a channel of its own. Given its binary with `--gpu`, `adapt.sh` installs it
with its SELinux policy and points Mesa at the socket. `sinty-gpu --probe`
checks the whole path from inside the guest: it creates a renderer, a Venus
context and a mappable blob, then writes the blob and reads it back.

An app's head shows that app alone, without the status bar or the taskbar.
The composer reports every head as a built-in panel, and Android keeps a
built-in panel to its own content once the framework is told that local
displays do not mirror the screen. Given
`sinty-overlay` with `--overlay`, `adapt.sh` builds a static overlay that
says so and installs it in the vendor partition. `sinty-overlay` signs it
with the key in the file given with `--key`, making one there the first
time; keep that file private and reuse it, since Android takes an update of
a preinstalled package only when the same key signs it.

```sh
guest/lineage/adapt.sh IMAGES [--composer COMPOSER] [--tasks TASKS]
    [--overlay build/sinty-overlay --key KEY]
guest/lineage/run.sh build/sinty-virtualization IMAGES DATA
```

### App windows

`sinty-windows SOCKET` connects to a monitor started with `--heads SOCKET` and
opens a Singularity window for every app. Every record is eight little-endian
32-bit words, the kind and the head first.

When the host has `/dev/udmabuf`, the window shows the app's own buffers:
the monitor turns each guest buffer into a dma-buf, sends it once with an id,
and for every commit sends the planes of the head, bottom first, by id and
position. The window answers when it shows a commit and no longer reads the
buffers of the one before; only then does the guest's commit complete, so the
guest never draws into a buffer the window still shows. Without
`/dev/udmabuf` the monitor draws each head into a memory file with two
frames and says which frame to show.

The window sends back pointer, wheel and key input, and asks to close the app
when it is closed.

The guest's task bridge watches the apps the user installs and sends each
one's package, label and icon; the monitor passes the list to `sinty-windows`
in a memory file. `sinty-windows` keeps a desktop entry and an icon for every
app in the user's data directory, removing them when the app goes, so the
apps start from the launcher like any other. `sinty-windows --launch PACKAGE`
asks the running instance to start an app in a window of its own.

`sinty-windows --install FILE`, which Android packages open with, reads the
package's name and icon with `sinty-apk` and asks the user to confirm. The
monitor copies the package into the partition `sinty_inbox` of a third NVMe
namespace that the guest can only read, backed by a memory file whose pages
are given back once the install ends, and the task bridge installs it from there through the package
manager. The dialog shows Android's error when the install fails.

Resizing a window resizes the guest's display behind it: the guest's display
driver reads the new size and Android reconnects the display with the new
mode, keeping the app on it.

The guest hears the host's microphone only after the user allows it. When an
app starts recording, `sinty-windows` asks once and keeps the answer in the
permission store, where the Privacy page of Settings shows it and can change
it at any time; until then, and whenever the program is not running, the
guest records silence.

## Build

Foundation SDK 1.1.0. The monitor needs `/dev/kvm`.

```sh
foundation build . -o build
```

`sinty-windows` is built with Meson and needs libsingularity.

```sh
meson setup build/sinty-windows sinty-windows && ninja -C build/sinty-windows
```

## License

GPL-3.0-only, see [LICENSE](LICENSE). Contributions under the [CLA](CLA.md).
`guest/android-x86/init` comes from Android-x86 and keeps its original license
header.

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
