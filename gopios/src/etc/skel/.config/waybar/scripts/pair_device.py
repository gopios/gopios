#!/usr/bin/env python3
import sys
import os
import time
import subprocess
import dbus
import dbus.service
import dbus.mainloop.glib
from gi.repository import GLib

AGENT_PATH = "/org/bluez/waybar_agent"
loop = None
pair_result = False

class WaybarAgent(dbus.service.Object):
    def __init__(self, bus, path):
        super().__init__(bus, path)

    @dbus.service.method("org.bluez.Agent1", in_signature="", out_signature="")
    def Release(self):
        pass

    @dbus.service.method("org.bluez.Agent1", in_signature="o", out_signature="s")
    def RequestPinCode(self, device):
        dev_name = get_device_name(device)
        proc = subprocess.Popen(
            ["rofi", "-dmenu", "-p", f"Enter PIN code for {dev_name}:", "-password", "-i"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True
        )
        pin, _ = proc.communicate()
        return pin.strip() if pin else "0000"

    @dbus.service.method("org.bluez.Agent1", in_signature="os", out_signature="")
    def DisplayPinCode(self, device, pincode):
        dev_name = get_device_name(device)
        subprocess.run(["rofi", "-e", f"Bluetooth PIN Code for {dev_name}:\n\n  {pincode}\n\nPlease enter this PIN code on your device."])

    @dbus.service.method("org.bluez.Agent1", in_signature="o", out_signature="u")
    def RequestPasskey(self, device):
        dev_name = get_device_name(device)
        proc = subprocess.Popen(
            ["rofi", "-dmenu", "-p", f"Enter 6-digit Passkey for {dev_name}:", "-i"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True
        )
        passkey, _ = proc.communicate()
        try:
            return dbus.UInt32(int(passkey.strip()))
        except Exception:
            return dbus.UInt32(0)

    @dbus.service.method("org.bluez.Agent1", in_signature="ouq", out_signature="")
    def DisplayPasskey(self, device, passkey, entered):
        dev_name = get_device_name(device)
        subprocess.run(["rofi", "-e", f"Bluetooth Pairing Passkey for {dev_name}:\n\n  {passkey:06d}\n\nType this passkey on {dev_name} and press Enter."])

    @dbus.service.method("org.bluez.Agent1", in_signature="ou", out_signature="")
    def RequestConfirmation(self, device, passkey):
        dev_name = get_device_name(device)
        proc = subprocess.Popen(
            ["rofi", "-dmenu", "-p", f"Passkey for {dev_name}: {passkey:06d}", "-i"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True
        )
        out, _ = proc.communicate(input="Yes (Confirm Passkey)\nNo (Reject)\n")
        if "yes" not in out.lower():
            raise dbus.exceptions.DBusException("org.bluez.Error.Rejected", "Passkey rejected by user")

    @dbus.service.method("org.bluez.Agent1", in_signature="o", out_signature="")
    def RequestAuthorization(self, device):
        pass

    @dbus.service.method("org.bluez.Agent1", in_signature="os", out_signature="")
    def AuthorizeService(self, device, uuid):
        pass

    @dbus.service.method("org.bluez.Agent1", in_signature="", out_signature="")
    def Cancel(self):
        pass


def get_device_name(device_path):
    try:
        bus = dbus.SystemBus()
        dev = dbus.Interface(bus.get_object("org.bluez", device_path), "org.freedesktop.DBus.Properties")
        return str(dev.Get("org.bluez.Device1", "Name"))
    except Exception:
        return "Device"


def pair_success_cb():
    global pair_result, loop
    pair_result = True
    if loop and loop.is_running():
        loop.quit()

def pair_error_cb(error):
    global pair_result, loop
    print(f"Pair error callback: {error}")
    pair_result = False
    if loop and loop.is_running():
        loop.quit()


def pair_and_connect(mac):
    global loop, pair_result
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()
    loop = GLib.MainLoop()

    # Register Rofi DBus Agent with NoInputNoOutput capability for BLE mice / devices
    try:
        agent_mgr = dbus.Interface(bus.get_object("org.bluez", "/org/bluez"), "org.bluez.AgentManager1")
        agent = WaybarAgent(bus, AGENT_PATH)
        try:
            agent_mgr.RegisterAgent(AGENT_PATH, "NoInputNoOutput")
        except Exception:
            agent_mgr.RegisterAgent(AGENT_PATH, "KeyboardDisplay")
        agent_mgr.RequestDefaultAgent(AGENT_PATH)
    except Exception as e:
        print(f"Agent setup info: {e}")

    dev_path = "/org/bluez/hci0/dev_" + mac.replace(":", "_").upper()
    try:
        dev_obj = bus.get_object("org.bluez", dev_path)
        dev = dbus.Interface(dev_obj, "org.bluez.Device1")
        props = dbus.Interface(dev_obj, "org.freedesktop.DBus.Properties")
    except Exception as e:
        print(f"Device error: {e}")
        return False

    # Stop scanning first
    try:
        adapter = dbus.Interface(bus.get_object("org.bluez", "/org/bluez/hci0"), "org.bluez.Adapter1")
        adapter.StopDiscovery()
    except Exception:
        pass

    try:
        props.Set("org.bluez.Device1", "Trusted", True)
    except Exception:
        pass

    is_paired = False
    try:
        is_paired = bool(props.Get("org.bluez.Device1", "Paired"))
    except Exception:
        pass

    if not is_paired:
        print(f"Pairing with {mac}...")
        dev.Pair(reply_handler=pair_success_cb, error_handler=pair_error_cb, timeout=45000)
        loop.run()
    else:
        pair_result = True

    # Connect device
    try:
        print(f"Connecting to {mac}...")
        dev.Connect()
        time.sleep(1)
        if bool(props.Get("org.bluez.Device1", "Connected")):
            return True
    except Exception as e:
        print(f"Connect error: {e}")

    # Fallback bluetoothctl call
    subprocess.run(["bluetoothctl", "connect", mac], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(1)
    try:
        return bool(props.Get("org.bluez.Device1", "Connected"))
    except Exception:
        return False


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(1)
    
    mac_addr = sys.argv[1].strip()
    success = pair_and_connect(mac_addr)
    sys.exit(0 if success else 1)
