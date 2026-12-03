#!/usr/bin/env python3
"""Portable wall-clock bound for CLIs; terminate their children too on timeout/interruption."""
import os,signal,subprocess,sys
process=subprocess.Popen(sys.argv[2:],start_new_session=True)
def stop(signum,frame):
 try:os.killpg(process.pid,signal.SIGTERM)
 except ProcessLookupError:pass
 try:process.wait(timeout=5)
 except subprocess.TimeoutExpired:os.killpg(process.pid,signal.SIGKILL);process.wait()
 raise SystemExit(128+signum)
signal.signal(signal.SIGTERM,stop);signal.signal(signal.SIGINT,stop)
try:raise SystemExit(process.wait(timeout=int(sys.argv[1])))
except subprocess.TimeoutExpired:stop(signal.SIGALRM,None)
