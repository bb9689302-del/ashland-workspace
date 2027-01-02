#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""S0 WP4 返工（D5）：CPU burner（模拟复核机后台负载；--with-load 轮用）。
父进程拉起 --workers 个 --worker 子进程（每个空转占满 1 个逻辑核），直到哨兵文件 --sentinel 被删除（或被 --max-seconds 兜底）。
析构安全：任何情况下（含父进程被强杀）worker 在哨兵文件消失后 ≤0.2 s 内自行退出。
优先级：默认把自身（父进程，子进程继承）设为 BELOW_NORMAL（Windows SetPriorityClass 0x4000），与 llama-server 同待遇——
  模拟「后台服务」：照样把 cores-2 个逻辑核占满（CPU 利用率仍 100%），但不与前台主线程抢调度量子；
  若用 NORMAL 空转占满，任何前台线程的单次回调墙钟都会被 OS 抢占拉长到 5–8 ms（测到的是调度抢占而非主线程工作量）。
用法：python -u cpu_burner.py --sentinel <file> --workers <N> [--max-seconds 900] [--priority below_normal|normal]
"""

import argparse
import ctypes
import os
import subprocess
import sys
import time

BELOW_NORMAL_PRIORITY_CLASS = 0x00004000
NORMAL_PRIORITY_CLASS = 0x00000020


def set_priority(which):
    """Windows：设置当前进程优先级类别；返回回读值（十六进制字符串）或 'n/a'。"""
    if os.name != "nt":
        return "n/a"
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.GetCurrentProcess.restype = ctypes.c_void_p
    k32.SetPriorityClass.argtypes = [ctypes.c_void_p, ctypes.c_uint32]
    k32.SetPriorityClass.restype = ctypes.c_int
    k32.GetPriorityClass.argtypes = [ctypes.c_void_p]
    k32.GetPriorityClass.restype = ctypes.c_uint32
    h = k32.GetCurrentProcess()
    val = BELOW_NORMAL_PRIORITY_CLASS if which == "below_normal" else NORMAL_PRIORITY_CLASS
    k32.SetPriorityClass(h, val)
    return hex(int(k32.GetPriorityClass(h)))


def worker(sentinel, max_seconds):
    t_end = time.time() + max_seconds
    x = 0
    while time.time() < t_end:
        if not os.path.exists(sentinel):
            break
        # 每 ~0.25 s 查一次哨兵；中间纯空转
        t0 = time.perf_counter()
        while time.perf_counter() - t0 < 0.2:
            for _ in range(20000):
                x = (x * 1103515245 + 12345) & 0x7FFFFFFF
    return 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sentinel", required=True)
    ap.add_argument("--workers", type=int, default=1)
    ap.add_argument("--max-seconds", type=float, default=900.0)
    ap.add_argument("--priority", choices=["below_normal", "normal"], default="below_normal")
    ap.add_argument("--worker", action="store_true")
    args = ap.parse_args()
    if args.worker:
        return worker(args.sentinel, args.max_seconds)
    got = set_priority(args.priority)
    sys.stderr.write("cpu_burner priority requested=%s readback=%s\n" % (args.priority, got))
    flags = 0x08000000 if os.name == "nt" else 0  # CREATE_NO_WINDOW
    procs = []
    for _ in range(max(1, args.workers)):
        procs.append(subprocess.Popen(
            [sys.executable, os.path.abspath(__file__), "--worker", "--sentinel", args.sentinel, "--max-seconds", str(args.max_seconds)],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, creationflags=flags))
    t_end = time.time() + args.max_seconds
    while time.time() < t_end:
        if not os.path.exists(args.sentinel):
            break
        if all(p.poll() is not None for p in procs):
            break
        time.sleep(0.2)
    for p in procs:
        try:
            if p.poll() is None:
                p.terminate()
        except Exception:
            pass
    for p in procs:
        try:
            p.wait(timeout=3)
        except Exception:
            try:
                p.kill()
            except Exception:
                pass
    return 0


if __name__ == "__main__":
    sys.exit(main())