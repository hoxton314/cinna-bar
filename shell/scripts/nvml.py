"""The few NVML readings the bar needs, over one connection kept open."""
import ctypes as c
from pathlib import Path
import re

library = None
PROC = Path("/proc/driver/nvidia/gpus")
PCI = Path("/sys/bus/pci/devices")
UNSUPPORTED = 3


class Utilization(c.Structure):
    _fields_ = [("gpu", c.c_uint), ("memory", c.c_uint)]


class Memory(c.Structure):  # nvmlMemory_v2_t, "used" excludes the reserved part
    _fields_ = [("version", c.c_uint), ("total", c.c_ulonglong), ("reserved", c.c_ulonglong),
                ("free", c.c_ulonglong), ("used", c.c_ulonglong)]


def call(name, *args, optional=False):
    code = getattr(library, name)(*args)
    if code == UNSUPPORTED and optional:
        return False
    if code:
        raise OSError(f"{name} failed with {code}")
    return True


def number(name, device, *args, scale=1):
    value = c.c_uint()
    return str(value.value / scale) if call(name, device, *args, c.byref(value), optional=True) else "N/A"


def read(index):
    device = c.c_void_p()
    call("nvmlDeviceGetHandleByIndex_v2", c.c_uint(index), c.byref(device))
    name = c.create_string_buffer(96)
    call("nvmlDeviceGetName", device, name, c.c_uint(96))
    load = Utilization()
    call("nvmlDeviceGetUtilizationRates", device, c.byref(load))
    memory = Memory(version=c.sizeof(Memory) | 2 << 24)
    call("nvmlDeviceGetMemoryInfo_v2", device, c.byref(memory))
    return [str(index), name.value.decode(errors="replace"), str(load.gpu),
            number("nvmlDeviceGetTemperature", device, c.c_uint(0)),
            str(memory.used / 1048576), str(memory.total / 1048576),
            number("nvmlDeviceGetPowerUsage", device, scale=1000),
            number("nvmlDeviceGetEnforcedPowerLimit", device, scale=1000),
            number("nvmlDeviceGetClockInfo", device, c.c_uint(0)),
            number("nvmlDeviceGetClockInfo", device, c.c_uint(2)),
            number("nvmlDeviceGetFanSpeed", device)]


def sleepers():
    """Cards the driver may power down when idle, as in most laptops."""
    def allowed(card):
        try:
            return re.search(r"^Runtime D3 status:\s+Enabled", (card / "power").read_text(), re.MULTILINE)
        except OSError:
            return False
    return [card.name for card in PROC.glob("*") if allowed(card)]


def asleep(card):
    try:
        return (PCI / card.lower() / "power/runtime_status").read_text().strip() == "suspended"
    except OSError:
        return False


def close():
    global library
    if library is not None:
        library.nvmlShutdown()
        library = None


def cards():
    """Rows in the order of system_stats' nvidia-smi query."""
    global library
    try:
        if library is None:
            library = c.CDLL("libnvidia-ml.so.1")
            call("nvmlInit_v2")
        count = c.c_uint()
        call("nvmlDeviceGetCount_v2", c.byref(count))
        return [read(i) for i in range(count.value)]
    except (OSError, AttributeError):
        # Driver updated or reset. Start over next time.
        close()
        raise
