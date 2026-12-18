"""Minimal agent-side example. Uses only the local tools. No application imports."""
import argparse
import json
from pathlib import Path
import subprocess


class Client:
    def __init__(self, path):
        self.worker = subprocess.Popen([path, "mcp"], stdin=subprocess.PIPE,
                                       stdout=subprocess.PIPE, text=True)
        self.serial = 0

    def send(self, method, params, notify=False):
        self.serial += 1
        obj = dict(jsonrpc="2.0", method=method, params=params)
        if not notify:
            obj["id"] = self.serial
        self.worker.stdin.write(json.dumps(obj)+"\n")
        self.worker.stdin.flush()
        if not notify:
            result = json.loads(self.worker.stdout.readline())
            assert result["id"] == self.serial and result["jsonrpc"] == "2.0"
            return result

    def call(self, name, data=None, expect_error=False):
        response = self.send("tools/call", {"name":"studio_"+name, "arguments": data or {}})
        reply = response["result"]
        assert reply["isError"] == expect_error, reply
        if not expect_error:
            return json.loads(reply["content"][0]["text"])

    def connect(self):
        assert "error" in self.send("tools/list", {})
        info = self.send("initialize", dict(protocolVersion="2025-11-25", capabilities={},
                                            clientInfo=dict(name="local-study", version="1")))
        assert "tools" in info["result"]["capabilities"]
        self.send("notifications/initialized", {}, True)
        names = {x["name"] for x in self.send("tools/list", {})["result"]["tools"]}
        assert names == {"studio_"+x for x in ["guide","context","check","explore","submit","inbox"]}
        assert self.send("ping", {})["result"] == {}
        assert "error" in self.send("tools/call", {"name": "apply"})

    def close(self):
        self.worker.stdin.close()
        assert self.worker.wait(timeout=10) == 0


def study(client, args):
    guide = client.call("guide")
    assert guide["baseline"] == "3.4"
    for invalid in [dict(command="echo"),dict(winner=True),dict(protectedRun=False),
                    dict(formula="nan"),dict(formula="0 uncertainty /"),dict(formula="risk "*60)]:
        client.call("check",{**guide["examples"][0],**invalid},expect_error=True)
    recipe=client.call("check",guide["examples"][1])
    assert recipe["method"]=="structure" and "comparison" not in recipe
    assert client.call("check",guide["examples"][2])["method"]=="review"
    if args.proposal:
        chosen=json.loads(args.proposal.read_text())
    else:
        candidates=[
            ("Early exploration","Novel candidates may be most useful in the first few pilots.",
             "uncertainty 1 progress - * 0.08 *"),
            ("Cost-aware exploration","A restart may be worth paying for when the prediction is uncertain.",
             "uncertainty 0.055 * cost 0.045 * -"),
            ("Local refinement","Late exploration may benefit from one-setting changes.",
             "nearby progress * 0.05 *"),
            ("Quality under conflict","When quality and latency conflict, a predicted quality drop may deserve a larger penalty.",
             "conflict risk * 0.75 * neg"),
            ("Reversible steps","A small preference for request-only changes could save setup time early on.",
             "restart build + 1 progress - * 0.035 * neg"),
            ("Conditional exploration","Favor information early and predicted utility late when the leader is uncertain.",
             "uncertainty 1 progress - * gain progress * + 0.08 *"),
        ]
        policies=[dict(kind="policy",title=t,hypothesis=h,formula=f) for t,h,f in candidates]
        results=client.call("explore",dict(policies=policies))["results"]
        assert len(results)==len(policies)
        def score(index):
            row=results[index]["comparison"]
            return row["proposed"] - row["baseline"] - .1 * row["costPercent"]
        choice=max(range(len(policies)),key=score)
        chosen=policies[choice]
        save(args.out/"Development.json",dict(proposals=policies,results=results,chosen=choice))
    result=client.call("check",chosen)
    assert result==client.call("check",chosen)
    assert result["comparison"]["cases"]==96
    save(args.out/"Proposal.json",chosen)
    save(args.out/"Check.json",result)
    print(chosen["title"], result["id"], result["comparison"]["proposed"],flush=True)
    if args.submit:
        receipt=client.call("submit",chosen)
        assert receipt["id"]==result["id"] and receipt==client.call("submit",chosen)
        matches=[x for x in client.call("inbox")["items"] if x["id"]==receipt["id"]]
        assert len(matches)==1 and matches[0]["proposal"]==chosen
        print("One pending proposal after two submissions")


def save(path,obj):
    path.write_text(json.dumps(obj,indent=2,sort_keys=True)+"\n")


if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("helper",type=Path)
    parser.add_argument("out",type=Path)
    parser.add_argument("--proposal",type=Path)
    parser.add_argument("--submit",action="store_true")
    args=parser.parse_args()
    args.out.mkdir(parents=True,exist_ok=True)
    client=Client(args.helper)
    try:
        client.connect()
        study(client,args)
    finally:
        client.close()
