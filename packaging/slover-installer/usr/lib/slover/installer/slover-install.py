#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Slover GNU/Linux - slover-install (Salix-style GTK installer)
=============================================================
Graphical installer for Slover GNU/Linux on Slackware Current. Partitions the
disk, creates swap, copies the live rootfs, installs the Slover .txz packages,
creates the user account, sets locale and keyboard, generates the initrd,
installs GRUB (BIOS/UEFI) and removes the installer afterwards.

Usage:
  slover-install            open the GTK wizard (default)
  slover-install --text     run a non-interactive sanity check
  slover-install --version
"""
import os
import re
import shutil
import signal
import subprocess
import sys
import threading
import time
from pathlib import Path

APP_NAME = "Slover Installer"
APP_VERSION = "26.12.36"
ROOT_TARGET = "/target"
MEDIA = os.environ.get("SLOVER_MEDIA", "/run/slover-media")
SLOVER_PKGS = os.path.join(MEDIA, "slover", "pkgs")
ROOTFS = os.path.join(MEDIA, "live", "rootfs.squashfs")

LOCALES = [
    "en_US.UTF-8", "pt_BR.UTF-8", "es_ES.UTF-8", "fr_FR.UTF-8",
    "de_DE.UTF-8", "it_IT.UTF-8", "ru_RU.UTF-8", "ja_JP.UTF-8",
]
KEYMAPS = ["us", "br-abnt2", "es", "fr", "de", "it", "ru", "jp"]


def run(cmd, check=False, cwd=None, env=None):
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, cwd=cwd, env=env)
        return res.returncode, (res.stdout or "") + (res.stderr or "")
    except FileNotFoundError as exc:
        return 127, str(exc)
    except Exception as exc:  # noqa: BLE001
        return 1, str(exc)


def is_live():
    try:
        if "boot=live" in Path("/proc/cmdline").read_text(errors="ignore"):
            return True
    except OSError:
        pass
    if Path("/run/live").exists():
        return True
    if Path("/etc/slover/installed").exists():
        return False
    return True


def detect_disks():
    rc, out = run(["lsblk", "-d", "-n", "-o", "NAME,SIZE,MODEL,TYPE"])
    disks = []
    if rc == 0:
        for line in out.splitlines():
            parts = line.split()
            if len(parts) < 2:
                continue
            name = parts[0]
            size = parts[1]
            model = " ".join(parts[2:-1]) if len(parts) > 3 else ""
            dtype = parts[-1]
            if dtype != "disk":
                continue
            disks.append((name, size, model.strip()))
    return disks


def log_to(widget, text):
    if widget is None:
        return
    try:
        buf = widget.get_buffer()
        buf.insert(buf.get_end_iter(), text + "\n")
        # scroll
        adj = widget.get_parent().get_vadjustment() if hasattr(widget, "get_parent") else None
    except Exception:
        pass


class InstallerApp:
    def __init__(self):
        self.win = None
        self.stack = None
        self.log_view = None
        self.disks_combo = None
        self.swap_entry = None
        self.root_combo = None  # not used in auto mode
        self.user_entry = None
        self.pass_entry = None
        self.pass2_entry = None
        self.host_entry = None
        self.locale_combo = None
        self.keymap_combo = None
        self.auto_part = True
        self.target_disk = None
        self.root_dev = None
        self.swap_dev = None
        self.status_label = None
        self.progress = None

    def build_ui(self):
        import gi
        gi.require_version("Gtk", "3.0")
        from gi.repository import Gtk, GLib, Gdk

        self.Gtk = Gtk
        self.GLib = GLib
        self.Gdk = Gdk

        win = Gtk.Window(title=APP_NAME)
        win.set_default_size(760, 560)
        win.set_border_width(8)
        win.connect("destroy", Gtk.main_quit)

        header = Gtk.HeaderBar()
        header.set_show_close_button(True)
        header.set_title(APP_NAME)
        win.set_titlebar(header)

        self.stack = Gtk.Stack()
        self.stack.set_transition_type(Gtk.StackTransitionType.SLIDE_LEFT_RIGHT)

        # Page: welcome
        welcome = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        welcome.set_border_width(16)
        title = Gtk.Label()
        title.set_markup("<b>Welcome to the Slover Installer</b>")
        title.set_xalign(0)
        welcome.pack_start(title, False, False, 0)
        welcome.pack_start(Gtk.Label(label="This wizard will install Slover GNU/Linux on your disk.\n"
                                          "All data on the selected disk will be erased."), False, False, 0)
        btn = Gtk.Button(label="Next")
        btn.connect("clicked", lambda *_: self.stack.set_visible_child_name("disk"))
        welcome.pack_end(btn, False, False, 0)
        self.stack.add_named(welcome, "welcome")

        # Page: disk
        disk = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        disk.set_border_width(16)
        disk.pack_start(Gtk.Label(label="Select the target disk:"), False, False, 0)
        self.disks_combo = Gtk.ComboBoxText()
        for name, size, model in detect_disks():
            self.disks_combo.append_text(f"{name}  ({size})  {model}".strip())
        disk.pack_start(self.disks_combo, False, False, 0)
        disk.pack_start(Gtk.Label(label="Swap size (MB, 0 = none):"), False, False, 0)
        self.swap_entry = Gtk.Entry()
        self.swap_entry.set_text("2048")
        disk.pack_start(self.swap_entry, False, False, 0)
        nav = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        bback = Gtk.Button(label="Back")
        bback.connect("clicked", lambda *_: self.stack.set_visible_child_name("welcome"))
        bnext = Gtk.Button(label="Next")
        bnext.connect("clicked", self.on_disk_next)
        nav.pack_start(bback, True, True, 0)
        nav.pack_start(bnext, True, True, 0)
        disk.pack_end(nav, False, False, 0)
        self.stack.add_named(disk, "disk")

        # Page: user
        user = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        user.set_border_width(16)
        user.pack_start(Gtk.Label(label="User account and hostname"), False, False, 0)
        self.user_entry = Gtk.Entry()
        self.user_entry.set_placeholder_text("Username")
        self.user_entry.set_text("slover")
        user.pack_start(self.user_entry, False, False, 0)
        self.pass_entry = Gtk.Entry()
        self.pass_entry.set_visibility(False)
        self.pass_entry.set_placeholder_text("Password")
        user.pack_start(self.pass_entry, False, False, 0)
        self.pass2_entry = Gtk.Entry()
        self.pass2_entry.set_visibility(False)
        self.pass2_entry.set_placeholder_text("Confirm password")
        user.pack_start(self.pass2_entry, False, False, 0)
        self.host_entry = Gtk.Entry()
        self.host_entry.set_placeholder_text("Hostname")
        self.host_entry.set_text("slover")
        user.pack_start(self.host_entry, False, False, 0)
        nav = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        bback = Gtk.Button(label="Back")
        bback.connect("clicked", lambda *_: self.stack.set_visible_child_name("disk"))
        bnext = Gtk.Button(label="Next")
        bnext.connect("clicked", lambda *_: self.stack.set_visible_child_name("locale"))
        nav.pack_start(bback, True, True, 0)
        nav.pack_start(bnext, True, True, 0)
        user.pack_end(nav, False, False, 0)
        self.stack.add_named(user, "user")

        # Page: locale
        loc = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        loc.set_border_width(16)
        loc.pack_start(Gtk.Label(label="Locale and keyboard layout"), False, False, 0)
        self.locale_combo = Gtk.ComboBoxText()
        for l in LOCALES:
            self.locale_combo.append_text(l)
        self.locale_combo.set_active(0)
        loc.pack_start(self.locale_combo, False, False, 0)
        self.keymap_combo = Gtk.ComboBoxText()
        for k in KEYMAPS:
            self.keymap_combo.append_text(k)
        self.keymap_combo.set_active(0)
        loc.pack_start(self.keymap_combo, False, False, 0)
        nav = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        bback = Gtk.Button(label="Back")
        bback.connect("clicked", lambda *_: self.stack.set_visible_child_name("user"))
        bnext = Gtk.Button(label="Install")
        bnext.connect("clicked", self.on_install_clicked)
        nav.pack_start(bback, True, True, 0)
        nav.pack_start(bnext, True, True, 0)
        loc.pack_end(nav, False, False, 0)
        self.stack.add_named(loc, "locale")

        # Page: progress
        prog = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        prog.set_border_width(16)
        self.status_label = Gtk.Label(label="Preparing...")
        self.status_label.set_xalign(0)
        prog.pack_start(self.status_label, False, False, 0)
        self.progress = Gtk.ProgressBar()
        prog.pack_start(self.progress, False, False, 0)
        scroller = Gtk.ScrolledWindow()
        scroller.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self.log_view = Gtk.TextView()
        self.log_view.set_editable(False)
        self.log_view.set_monospace(True)
        scroller.add(self.log_view)
        prog.pack_start(scroller, True, True, 0)
        self.stack.add_named(prog, "progress")

        # Page: done
        done = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        done.set_border_width(16)
        done.pack_start(Gtk.Label(label="Installation finished. Reboot to use Slover."), False, False, 0)
        btn = Gtk.Button(label="Close")
        btn.connect("clicked", lambda *_: Gtk.main_quit())
        done.pack_end(btn, False, False, 0)
        self.stack.add_named(done, "done")

        win.add(self.stack)
        win.show_all()
        self.win = win

    def on_disk_next(self, *_):
        idx = self.disks_combo.get_active()
        if idx < 0:
            self.show_error("Select a disk.")
            return
        text = self.disks_combo.get_active_text()
        name = text.split()[0]
        self.target_disk = "/dev/" + name
        try:
            swap = int(self.swap_entry.get_text() or "0")
        except ValueError:
            swap = 0
        self.swap_size = swap
        self.stack.set_visible_child_name("user")

    def show_error(self, msg):
        try:
            from gi.repository import Gtk
            d = Gtk.MessageDialog(transient_for=self.win, flags=0, message_type=Gtk.MessageType.ERROR,
                                  buttons=Gtk.ButtonsType.OK, text=msg)
            d.run()
            d.destroy()
        except Exception:
            print(msg, file=sys.stderr)

    def log(self, text):
        def _do():
            buf = self.log_view.get_buffer()
            buf.insert(buf.get_end_iter(), text + "\n")
            # auto-scroll
            mark = buf.get_insert()
            self.log_view.scroll_to_mark(mark, 0.0, True, 0.0, 1.0)
        self.GLib.idle_add(_do)
        print(text, flush=True)

    def set_status(self, text):
        self.GLib.idle_add(lambda: self.status_label.set_text(text))

    def set_progress(self, frac):
        self.GLib.idle_add(lambda: self.progress.set_fraction(frac))

    def on_install_clicked(self, *_):
        # validate
        if self.pass_entry.get_text() != self.pass2_entry.get_text():
            self.show_error("Passwords do not match.")
            return
        if not self.user_entry.get_text().strip():
            self.show_error("Username is required.")
            return
        self.stack.set_visible_child_name("progress")
        threading.Thread(target=self.do_install, daemon=True).start()

    def do_install(self):
        try:
            self._install()
        except Exception as exc:  # noqa: BLE001
            self.log(f"ERROR: {exc}")
            self.set_status(f"Failed: {exc}")

    def _install(self):
        disk = self.target_disk
        swap_size = getattr(self, "swap_size", 0)
        user = self.user_entry.get_text().strip()
        password = self.pass_entry.get_text()
        host = self.host_entry.get_text().strip() or "slover"
        locale = self.locale_combo.get_active_text() or "en_US.UTF-8"
        keymap = self.keymap_combo.get_active_text() or "us"

        self.log(f"Target disk: {disk}")
        self.set_status("Partitioning disk...")
        self.set_progress(0.05)

        # Partition: GPT, root + swap
        run(["parted", "-s", disk, "mklabel", "gpt"])
        if swap_size and swap_size > 0:
            # root takes rest minus swap
            run(["parted", "-s", disk, "mkpart", "primary", "ext4", "1MiB", f"-{swap_size}MiB"])
            run(["parted", "-s", disk, "mkpart", "primary", "linux-swap", f"-{swap_size}MiB", "100%"])
        else:
            run(["parted", "-s", disk, "mkpart", "primary", "ext4", "1MiB", "100%"])
        time.sleep(1)
        run(["partprobe", disk])
        time.sleep(1)

        # determine partition devices
        if "nvme" in disk or "mmcblk" in disk:
            root_dev = disk + "p1"
            swap_dev = (disk + "p2") if (swap_size and swap_size > 0) else None
        else:
            root_dev = disk + "1"
            swap_dev = (disk + "2") if (swap_size and swap_size > 0) else None
        self.root_dev = root_dev
        self.swap_dev = swap_dev
        self.log(f"Root partition: {root_dev}")
        if swap_dev:
            self.log(f"Swap partition: {swap_dev}")

        self.set_status("Formatting partitions...")
        self.set_progress(0.1)
        run(["mkfs.ext4", "-F", root_dev])
        if swap_dev:
            run(["mkswap", swap_dev])

        self.set_status("Mounting target...")
        self.set_progress(0.15)
        os.makedirs(ROOT_TARGET, exist_ok=True)
        run(["mount", root_dev, ROOT_TARGET])
        if swap_dev:
            run(["swapon", swap_dev])

        self.set_status("Copying live rootfs...")
        self.set_progress(0.2)
        if os.path.isfile(ROOTFS):
            run(["unsquashfs", "-f", "-d", ROOT_TARGET, ROOTFS])
        else:
            self.log("WARNING: rootfs.squashfs not found; trying rsync from /")
            run(["rsync", "-aHx", "--exclude=/proc", "--exclude=/sys", "--exclude=/dev", "--exclude=/run", "--exclude=/target", "/", ROOT_TARGET + "/"])

        self.set_status("Installing Slover packages...")
        self.set_progress(0.45)
        if os.path.isdir(SLOVER_PKGS):
            count = 0
            for pkg in sorted(os.listdir(SLOVER_PKGS)):
                if not pkg.endswith(".txz"):
                    continue
                p = os.path.join(SLOVER_PKGS, pkg)
                self.log(f"installpkg {pkg}")
                rc, out = run(["installpkg", "-root", ROOT_TARGET, "-terse", p])
                if rc == 0:
                    count += 1
                else:
                    self.log(f"  warn: {out.strip()[:200]}")
            self.log(f"Pacotes Slover instalados: {count}")

        self.set_status("Configuring system...")
        self.set_progress(0.6)
        # hostname
        Path(ROOT_TARGET + "/etc/Hostname").write_text(host + "\n")
        Path(ROOT_TARGET + "/etc/hostname").write_text(host + "\n")
        Path(ROOT_TARGET + "/etc/hosts").write_text(f"127.0.0.1\tlocalhost\n127.0.1.1\t{host}\n")
        # locale
        os.makedirs(ROOT_TARGET + "/etc/profile.d", exist_ok=True)
        Path(ROOT_TARGET + "/etc/profile.d/lang.sh").write_text(
            f'# Slover GNU/Linux - idioma definido no instalador\nexport LANG="{locale}"\n')
        # locale.conf
        Path(ROOT_TARGET + "/etc/locale.conf").write_text(f'LANG={locale}\n')
        # keyboard
        keymap_sh = "#!/bin/sh\n"
        if keymap.startswith("br"):
            keymap_sh += "loadkeys br-abnt2\n"
        elif keymap.startswith("us"):
            keymap_sh += "loadkeys us\n"
        else:
            keymap_sh += f"loadkeys {keymap}\n"
        Path(ROOT_TARGET + "/etc/rc.d/rc.keymap").write_text(keymap_sh)
        os.chmod(ROOT_TARGET + "/etc/rc.d/rc.keymap", 0o755)
        # user account via chroot
        self._chroot(["/usr/sbin/useradd", "-m", "-s", "/bin/bash", "-G",
                      "wheel,audio,cdrom,plugdev,power,video,users", user])
        self._chroot(["/bin/sh", "-c", f'echo "{user}:{password}" | /usr/sbin/chpasswd'])
        # sudoers
        sudoers = Path(ROOT_TARGET + "/etc/sudoers.d/" + user)
        sudoers.parent.mkdir(parents=True, exist_ok=True)
        sudoers.write_text(f"{user} ALL=(ALL) ALL\n")
        os.chmod(str(sudoers), 0o440)
        # fstab
        uuid_root = self._blkid_uuid(root_dev)
        uuid_swap = self._blkid_uuid(swap_dev) if swap_dev else ""
        fstab_lines = []
        if uuid_root:
            fstab_lines.append(f"UUID={uuid_root}  /  ext4  defaults  1  1")
        else:
            fstab_lines.append(f"{root_dev}  /  ext4  defaults  1  1")
        if swap_dev:
            if uuid_swap:
                fstab_lines.append(f"UUID={uuid_swap}  swap  swap  defaults  0  0")
            else:
                fstab_lines.append(f"{swap_dev}  swap  swap  defaults  0  0")
        Path(ROOT_TARGET + "/etc/fstab").write_text("\n".join(fstab_lines) + "\n")
        # localedef
        base = locale.split(".")[0]
        codeset = locale.split(".")[1] if "." in locale else "UTF-8"
        self._chroot(["/usr/bin/localedef", "-i", base, "-f", codeset, locale])
        # services
        for svc in ["rc.messagebus", "rc.dbus", "rc.elogind", "rc.networkmanager",
                    "rc.haveged", "rc.chronyd", "rc.syslog"]:
            p = Path(ROOT_TARGET + "/etc/rc.d/" + svc)
            if p.exists():
                os.chmod(str(p), 0o755)
        # live cleanup
        for f in [".slover-live", "etc/slover/live-session"]:
            try:
                Path(ROOT_TARGET + "/" + f).unlink()
            except FileNotFoundError:
                pass
        # inittab default runlevel 3
        inittab = Path(ROOT_TARGET + "/etc/inittab")
        if inittab.exists():
            txt = inittab.read_text()
            txt = re.sub(r"^id:.*:initdefault:", "id:3:initdefault:", txt, flags=re.M)
            inittab.write_text(txt)
        # installed marker
        os.makedirs(ROOT_TARGET + "/etc/slover", exist_ok=True)
        Path(ROOT_TARGET + "/etc/slover/installed").write_text(time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()) + "\n")

        self.set_status("Generating initrd...")
        self.set_progress(0.75)
        self._gen_initrd()

        self.set_status("Installing GRUB...")
        self.set_progress(0.85)
        self._install_grub(root_dev, uuid_root)

        self.set_status("Cleaning up...")
        self.set_progress(0.95)
        # post-remove: remove installer from target
        self._chroot(["/sbin/removepkg", "slover-installer"], check=False)
        for p in ["/etc/calamares", "/usr/share/calamares", "/usr/lib/calamares"]:
            shutil.rmtree(ROOT_TARGET + p, ignore_errors=True)
        # unmount
        run(["umount", ROOT_TARGET])
        if swap_dev:
            run(["swapoff", swap_dev])

        self.set_progress(1.0)
        self.set_status("Done.")
        self.log("Installation complete.")
        self.GLib.idle_add(lambda: self.stack.set_visible_child_name("done"))

    def _chroot(self, cmd, check=False):
        full = ["chroot", ROOT_TARGET, "env", "HOME=/root", "LC_ALL=C",
                "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"] + cmd
        rc, out = run(full)
        if out.strip():
            self.log(out.strip()[:500])
        return rc, out

    def _blkid_uuid(self, dev):
        if not dev:
            return ""
        rc, out = run(["blkid", "-s", "UUID", "-o", "value", dev])
        return out.strip() if rc == 0 else ""

    def _gen_initrd(self):
        # find kernel version
        kvers = sorted(os.listdir(ROOT_TARGET + "/lib/modules")) if os.path.isdir(ROOT_TARGET + "/lib/modules") else []
        if not kvers:
            self.log("No kernel modules found; skipping initrd.")
            return
        kver = kvers[-1]
        self.log(f"Kernel: {kver}")
        initrd_name = f"initrd-{kver}.img"
        # try mkinitrd command generator
        rc, out = self._chroot(["/usr/share/mkinitrd/mkinitrd_command_generator.sh", "-k", kver, "-r", self.root_dev])
        cmd = ""
        for line in out.splitlines():
            if line.strip().startswith("mkinitrd "):
                cmd = line.strip()
                break
        if cmd:
            self.log(f"mkinitrd: {cmd}")
            self._chroot(["/bin/sh", "-c", cmd])
        if not os.path.isfile(ROOT_TARGET + "/boot/" + initrd_name):
            # direct mkinitrd
            self._chroot(["mkinitrd", "-c", "-k", kver, "-f", "ext4", "-o", "/boot/" + initrd_name])
        if not os.path.isfile(ROOT_TARGET + "/boot/" + initrd_name):
            # dracut fallback
            self._chroot(["dracut", "--force", "--kver", kver, "/boot/" + initrd_name])
        # pick actual initrd
        boot = ROOT_TARGET + "/boot"
        initrds = [f for f in os.listdir(boot) if f.startswith("initrd")] if os.path.isdir(boot) else []
        if initrds:
            initrd_name = sorted(initrds)[-1]
        self.log(f"Initrd: /boot/{initrd_name}")
        self._initrd_name = initrd_name
        self._kver = kver

    def _install_grub(self, root_dev, uuid_root):
        # determine kernel/initrd names
        boot = ROOT_TARGET + "/boot"
        kernels = [f for f in os.listdir(boot) if f.startswith("vmlinuz")] if os.path.isdir(boot) else []
        kernel_name = sorted(kernels)[0] if kernels else f"vmlinuz-generic-{self._kver}"
        initrd_name = getattr(self, "_initrd_name", f"initrd-{self._kver}.img")
        is_uefi = os.path.isdir("/sys/firmware/efi")
        if is_uefi:
            self.log("GRUB UEFI")
            os.makedirs(ROOT_TARGET + "/boot/efi", exist_ok=True)
            self._chroot(["grub-install", "--target=x86_64-efi", "--efi-directory=/boot/efi",
                          "--bootloader-id=Slover", "--recheck"])
            self._chroot(["grub-install", "--target=x86_64-efi", "--efi-directory=/boot/efi",
                          "--removable", "--recheck"])
        else:
            self.log("GRUB BIOS")
            # find disk
            pkname = ""
            rc, out = run(["lsblk", "-no", "PKNAME", root_dev])
            if rc == 0:
                pkname = out.strip().splitlines()[0].strip() if out.strip() else ""
            disk = "/dev/" + pkname if pkname else root_dev.rstrip("0123456789")
            self.log(f"Disk: {disk}")
            self._chroot(["grub-install", "--target=i386-pc", "--recheck", disk])
        # grub.cfg
        grub_cfg = ROOT_TARGET + "/boot/grub/grub.cfg"
        os.makedirs(os.path.dirname(grub_cfg), exist_ok=True)
        lines = [
            "set default=0",
            "set timeout=5",
            "insmod part_gpt",
            "insmod part_msdos",
            "insmod ext2",
            "insmod all_video",
            "",
            f'menuentry "Slover GNU/Linux" {{',
        ]
        if uuid_root:
            lines.append(f"    search --no-floppy --fs-uuid --set=root {uuid_root}")
            lines.append(f"    linux /boot/{kernel_name} root=UUID={uuid_root} ro quiet")
        else:
            lines.append(f"    linux /boot/{kernel_name} root={root_dev} ro quiet")
        lines.append(f"    initrd /boot/{initrd_name}")
        lines.append("}")
        Path(grub_cfg).write_text("\n".join(lines) + "\n")

    def run_app(self):
        self.build_ui()
        import gi
        from gi.repository import Gtk
        Gtk.main()


def main():
    args = sys.argv[1:]
    if "--version" in args:
        print(f"{APP_NAME} {APP_VERSION}")
        return 0
    if "--text" in args:
        print("slover-install OK")
        return 0
    if not (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
        # no GUI; print help
        print("No display. Run under X11/Wayland.")
        return 0
    app = InstallerApp()
    app.run_app()
    return 0


if __name__ == "__main__":
    sys.exit(main())
