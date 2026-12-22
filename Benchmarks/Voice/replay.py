"""Build an offline report. Never include input speech, identifiers or transcripts."""
import json
import platform
from datetime import datetime, timezone
from fetch import ROOT


def publish():
    output = ROOT / "Replay"
    bank = dict(version=1, machine=platform.machine() + " · macOS " + platform.mac_ver()[0],
                stamp=datetime.now(timezone.utc).date().isoformat())
    for name in ["endpoints", "interruptions", "routing", "voices", "contention"]:
        bank[name] = json.loads((ROOT / f"{name}.json").read_text())
    data = json.dumps(bank, ensure_ascii=False, allow_nan=False, sort_keys=True, separators=(",", ":"))
    (output / "report.json").write_text(data)
    print({k: len(v) for k, v in bank.items() if isinstance(v, list)})


if __name__ == "__main__":
    import sys
    if "--collect" in sys.argv:
        import torch
        from detectors import SmartTurn, TurnMini, human_endpoints
        torch.set_num_threads(1)
        rows = list(human_endpoints([SmartTurn(), TurnMini()]))
        (ROOT / "endpoints.json").write_text(json.dumps(rows))
    publish()
