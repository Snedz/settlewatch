#!/usr/bin/env python3
"""Captions-only demo video (no voice, no face). Usage: make_video.py OUT.mp4 [--live deployments/lasna-sepolia.json]
Without --live it renders the LOCAL SIMULATION cut from /tmp/cxt/video/* (clearly labelled). With --live it adds the
Lasna slide using the real public addresses + tx hashes."""
import json, subprocess, sys, os, shutil
from PIL import Image, ImageDraw, ImageFont
OUT = sys.argv[1]; LIVE = json.load(open(sys.argv[sys.argv.index("--live")+1])) if "--live" in sys.argv else None
V = "/tmp/cxt/video"; W, H = 1280, 720
F = lambda n, s: ImageFont.truetype(n, s)
SANS, MONO = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf"
BG, FG, ACC, DIM, OK, BAD = (14,17,24), (232,236,244), (110,168,255), (130,140,160), (90,214,140), (255,120,120)
frames = []   # (png path, seconds)
def new(): im = Image.new("RGB", (W, H), BG); return im, ImageDraw.Draw(im)
def wrap(d, text, font, width):
    out = []
    for para in text.split("\n"):
        line = ""
        for w in para.split(" "):
            t = (line + " " + w).strip()
            if d.textlength(t, font=font) <= width: line = t
            else: out.append(line); line = w
        out.append(line)
    return out
def card(title, body, secs, tag=None, mono_lines=None, color=FG):
    im, d = new(); d.rectangle([0,0,W,8], fill=ACC)
    d.text((60,50), title, font=F(SANS,44), fill=ACC)
    y = 130
    if body:
        for ln in wrap(d, body, F(SANS,30), W-120): d.text((60,y), ln, font=F(SANS,30), fill=color); y += 44
    if mono_lines:
        y += 10; d.rounded_rectangle([50,y-8,W-50,min(H-70,y+len(mono_lines)*30+16)], 10, fill=(8,10,15))
        for ln in mono_lines: d.text((66,y), ln, font=F(MONO,21), fill=(205,214,230)); y += 30
    if tag: d.text((60,H-48), tag, font=F(SANS,20), fill=DIM)
    p = f"{V}/f{len(frames):02d}.png"; im.save(p); frames.append((p, secs))
def trunc(s, n=96): return s if len(s) <= n else s[:n-1] + "…"
SIM = "LOCAL SIMULATION (anvil + mocked Reactive system contract): not Lasna" if not LIVE else "Ethereum Sepolia + Reactive Lasna testnet"
sm = json.load(open(f"{V}/sim_matched.json")); se = json.load(open(f"{V}/sim_exception.json"))
tests = open(f"{V}/tests.txt").read().strip().splitlines(); npass = len([t for t in tests if t.startswith("[PASS]")])

card("SettleWatch", "Set it and forget it: a two-leg settlement matcher on Reactive Omni.\nTrack: Set It and Forget It.", 5, "Reactive Omni Buildathon  |  captions only, no voice")
card("The chore", "You pay an escrow. Later the escrow pays the payee. Somebody has to check the two amounts match, in the right order, in time, and then record it. Usually that is a bot, a cron job, or you.", 8)
card("The idea", "A Reactive contract watches both ERC-20 Transfer logs on the origin chain by itself. When the legs agree it triggers a callback on the destination chain. No keeper, no server, nothing left running by you.", 9)
card("How it works", None, 11, mono_lines=[
  "leg 1   payer  -> escrow   (Transfer log, subscription #1)",
  "leg 2   escrow -> payee    (Transfer log, subscription #2)",
  "",
  "SettleWatchReactive.react()  [Reactive network]",
  "   same amount + right order + within window ?",
  "      yes -> callback  settlementMatched(...)",
  "      no  -> callback  settlementException(..., reason)",
  "",
  "SettlementRegistry  [destination chain]",
  "   accepts only: callback proxy + our reactive contract",
  "   one verdict, final, emitted as an event"])
card("Safe by default", "Wrong amount, late, or out-of-order legs never auto-release: they raise an exception with a reason code (1 amount, 2 late, 3 out of order). Leg 1 can be pinned to one payer so strangers cannot send dust to poison the match. react() never reverts.", 10)
card("Proof 1: tests", f"{npass} Foundry tests pass, including a fuzz test of the match rule.", 3, tag="forge test")
card("forge test", None, 8, mono_lines=[l for l in tests if l.startswith("[PASS]")][:18] + [tests[-1]] if len(tests) > 18 else tests)
def run_card(label, sj, st, color):
    lines = [f"token     {sj['token']}", f"escrow    {sj['escrow']}", f"reactive  {sj['reactive']}", f"registry  {sj['registry']}", "",
             f"leg 1 tx  {trunc(sj['leg1_tx'])}", f"leg 2 tx  {trunc(sj['leg2_tx'])}", f"callback  {trunc(sj['callback_tx'])}", "", st]
    card(label, None, 10, tag=SIM, mono_lines=lines, color=color)
mt = open(f"{V}/sim_matched.state").read().strip(); et = open(f"{V}/sim_exception.state").read().strip()
card("Demo A: legs agree", "100 sUSD goes payer -> escrow, then escrow -> payee for the same 100. The reactive contract sees both logs and requests the callback.", 7, tag=SIM)
run_card("Result A: Matched", sm, f"registry.state = Matched (1)   {mt}", OK)
card("Demo B: legs disagree", "Same flow, but the escrow releases 99 instead of 100. The registry must NOT record a match.", 6, tag=SIM)
run_card("Result B: Exception", se, f"registry.state = Exception (2), reason 1 = amount mismatch   {et}", BAD)
if LIVE:
    lines = [f"{k:<10}{LIVE[k]}" for k in ("reactive","registry","token","escrow") if k in LIVE] + ["", "leg1_tx    "+trunc(LIVE.get("leg1_tx","")), "leg2_tx    "+trunc(LIVE.get("leg2_tx","")), "callback   "+trunc(LIVE.get("callback_tx",""))]
    card("Live on testnet", "Reactive Lasna (5318007) + Ethereum Sepolia. Every address and hash is public and verifiable.", 12, mono_lines=lines, tag="lasna.reactscan.net")
else:
    card("Next: live on Lasna", "These runs use a local simulator. The same scripts deploy to Reactive Lasna + Ethereum Sepolia with one command; the live addresses and transaction hashes go in the submission.", 8, tag=SIM)
card("Try it", "git clone, forge test, then script/settlewatch.sh all. MIT licensed. Built during the Reactive Omni Buildathon.", 6, tag="Reactive Omni Buildathon | Set It and Forget It")
# render
lst = f"{V}/list.txt"
with open(lst, "w") as f:
    for p, s in frames: f.write(f"file '{p}'\nduration {s}\n")
    f.write(f"file '{frames[-1][0]}'\n")
subprocess.run(["ffmpeg","-y","-loglevel","error","-f","concat","-safe","0","-i",lst,"-vf","fps=24,format=yuv420p","-c:v","libx264","-crf","24",OUT], check=True)
print(OUT, sum(s for _, s in frames), "seconds")
