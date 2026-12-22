"""List selectable PipeWire node IDs using WirePlumber's default-node rules."""
import json
import subprocess


def selectable(info, devices):
    props = info["props"]
    media = props.get("media.class")
    if media not in ("Audio/Sink", "Audio/Source", "Audio/Source/Virtual", "Audio/Duplex"):
        return False
    direction = "n-input-ports" if media == "Audio/Sink" else "n-output-ports"
    if not info.get(direction):
        return False

    profile = props.get("card.profile.device")
    params = devices.get(props.get("device.id"))
    if profile is None or not params:
        return True

    # A current route takes precedence. Otherwise check all possible routes.
    # Unknown availability and profiles without routes are valid.
    for route in params.get("Route", []):
        if route.get("device") == profile:
            return route.get("available") != "no"
    routes = [r for r in params.get("EnumRoute", []) if profile in r.get("devices", [])]
    return not routes or any(r.get("available") != "no" for r in routes)


if __name__ == "__main__":
    graph = json.loads(subprocess.check_output(["pw-dump"]))
    devices = {obj["id"]: obj["info"]["params"] for obj in graph
               if obj["type"] == "PipeWire:Interface:Device"}
    print(json.dumps([obj["id"] for obj in graph
                      if obj["type"] == "PipeWire:Interface:Node"
                      and selectable(obj["info"], devices)]))
