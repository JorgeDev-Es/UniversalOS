#!/usr/bin/env python3
"""Unlock a BitLocker or LUKS block device via UDisks2 and mount its cleartext volume.

Reads the passphrase or 48-digit BitLocker recovery key from stdin so secrets never appear
in process arguments (/proc/<pid>/cmdline). Prints "Mounted <dev> at <mountpoint>." on stdout.
"""
import sys
import time
import dbus

UDISKS = "org.freedesktop.UDisks2"
OBJ_MGR = "org.freedesktop.DBus.ObjectManager"
PROPS = "org.freedesktop.DBus.Properties"
IF_MGR = f"{UDISKS}.Manager"
IF_ENC = f"{UDISKS}.Encrypted"
IF_FS = f"{UDISKS}.Filesystem"


def decode_ay(raw) -> str:
    data = bytes(raw)
    return data.split(b"\x00", 1)[0].decode("utf-8", errors="replace")


def friendly_error(exc: Exception) -> str:
    msg = str(exc)
    low = msg.lower()
    if any(k in low for k in ("no key available", "wrong passphrase", "failed to activate device", "invalid key", "cannot unlock", "key does not match")):
        return "Wrong password or recovery key."
    if "notauthorized" in low or "not authorized" in low:
        return "Permission denied."
    if "busy" in low:
        return "Drive is still in use."
    if "unknown interface" in low or "does not have interface" in low or "no such interface" in low:
        return "This drive is not encrypted."
    if "invalid device specification" in low or "no such device" in low:
        return "Drive could not be found."
    line = msg.splitlines()[-1].strip()
    if ": " in line and line.startswith("org.freedesktop."):
        line = line.split(": ", 1)[1].strip()
    return line or "Could not unlock drive."


def normalize_passphrase(raw: str) -> str:
    text = raw.rstrip("\r\n")
    digits = text.replace("-", "").replace(" ", "")
    if len(digits) == 48 and digits.isdigit():
        return "-".join(digits[i:i + 6] for i in range(0, 48, 6))
    return text


def main() -> int:
    if len(sys.argv) < 2 or not sys.argv[1]:
        sys.stderr.write("usage: unlock-drive.py <block-device>\n")
        return 2

    dev_path = sys.argv[1]
    passphrase = normalize_passphrase(sys.stdin.read())
    if not passphrase:
        sys.stderr.write("No password or recovery key entered.\n")
        return 1

    try:
        bus = dbus.SystemBus()
        mgr_obj = bus.get_object(UDISKS, "/org/freedesktop/UDisks2/Manager")
        mgr = dbus.Interface(mgr_obj, IF_MGR)
        # UDisks2 Manager.ResolveDevice expects "path" as a D-Bus string (s), not a byte array (ay).
        resolved = mgr.ResolveDevice(
            dbus.Dictionary({"path": dbus.String(dev_path)}, signature="sv"),
            dbus.Dictionary({}, signature="sv"),
        )
        if not resolved:
            sys.stderr.write("drive not found\n")
            return 1

        enc_path = str(resolved[0])
        enc_obj = bus.get_object(UDISKS, enc_path)
        enc_props = dbus.Interface(enc_obj, PROPS)

        # Reuse an already-unlocked cleartext device if present, otherwise unlock via UDisks2
        cleartext = str(enc_props.Get(IF_ENC, "CleartextDevice"))
        if not cleartext or cleartext == "/":
            enc_iface = dbus.Interface(enc_obj, IF_ENC)
            cleartext = str(enc_iface.Unlock(passphrase, dbus.Dictionary({}, signature="sv"), timeout=120))

        # Wait briefly for udev/UDisks2 to expose the Filesystem interface on the unlocked mapper
        fs_obj = None
        for _ in range(30):
            root_mgr = dbus.Interface(bus.get_object(UDISKS, "/org/freedesktop/UDisks2"), OBJ_MGR)
            objs = root_mgr.GetManagedObjects()
            if cleartext in objs and IF_FS in objs[cleartext]:
                fs_obj = bus.get_object(UDISKS, cleartext)
                break
            time.sleep(0.1)

        if fs_obj is None:
            sys.stderr.write("unlocked, but no mountable filesystem was found\n")
            return 1

        fs_props = dbus.Interface(fs_obj, PROPS)
        mounts = fs_props.Get(IF_FS, "MountPoints")
        if mounts:
            mp = decode_ay(mounts[0])
        else:
            fs_iface = dbus.Interface(fs_obj, IF_FS)
            mp = str(fs_iface.Mount(dbus.Dictionary({}, signature="sv"), timeout=120))

        sys.stdout.write(f"Mounted {dev_path} at {mp}.\n")
        return 0
    except Exception as exc:
        sys.stderr.write(friendly_error(exc) + "\n")
        return 1


if __name__ == "__main__":
    sys.exit(main())
