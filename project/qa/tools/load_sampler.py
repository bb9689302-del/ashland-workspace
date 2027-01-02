#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""S0 WP4 返工（D5）：负载快照采样器（仅标准库 + Win32 ctypes，Windows）。
由 wp4_async_test.gd 用 OS.create_process 拉起（不阻塞 Godot 主线程），每 --interval 秒向 --out 追加一行 JSON：
  {"t": <epoch_ms>, "total_cpu_pct": x, "avail_mb": n, "llama_cpu_pct": x, "llama_procs": n,
   "top": [{"name":..,"pid":..,"cpu_pct":..}, ...], "procs": n}
口径：
  total_cpu_pct  = 100 * (1 - Δidle / Δ(kernel+user))         （GetSystemTimes，整机）
  proc cpu_pct   = 100 * Δproc_cpu / Δwall / 逻辑核数          （任务管理器口径，占整机百分比）
  llama_cpu_pct  = 所有映像名 llama-server.exe 进程之和
  top            = 其余 cpu_pct > 10 的进程按 cpu 降序取前 5
  avail_mb       = GlobalMemoryStatusEx.ullAvailPhys / 1MB
用法：python -u load_sampler.py --out <jsonl> [--interval 0.5] [--max-seconds 3600]
"""

import argparse
import ctypes
import ctypes.wintypes as wt
import json
import os
import sys
import time

k32 = ctypes.WinDLL("kernel32", use_last_error=True)
psapi = ctypes.WinDLL("psapi", use_last_error=True)


class FILETIME(ctypes.Structure):
    _fields_ = [("lo", wt.DWORD), ("hi", wt.DWORD)]


class MEMORYSTATUSEX(ctypes.Structure):
    _fields_ = [
        ("dwLength", wt.DWORD), ("dwMemoryLoad", wt.DWORD),
        ("ullTotalPhys", ctypes.c_uint64), ("ullAvailPhys", ctypes.c_uint64),
        ("ullTotalPageFile", ctypes.c_uint64), ("ullAvailPageFile", ctypes.c_uint64),
        ("ullTotalVirtual", ctypes.c_uint64), ("ullAvailVirtual", ctypes.c_uint64),
        ("ullAvailExtendedVirtual", ctypes.c_uint64),
    ]


k32.GetSystemTimes.restype = wt.BOOL
k32.GetSystemTimes.argtypes = [ctypes.POINTER(FILETIME), ctypes.POINTER(FILETIME), ctypes.POINTER(FILETIME)]
k32.GlobalMemoryStatusEx.restype = wt.BOOL
k32.GlobalMemoryStatusEx.argtypes = [ctypes.POINTER(MEMORYSTATUSEX)]
k32.OpenProcess.restype = wt.HANDLE
k32.OpenProcess.argtypes = [wt.DWORD, wt.BOOL, wt.DWORD]
k32.CloseHandle.restype = wt.BOOL
k32.CloseHandle.argtypes = [wt.HANDLE]
k32.GetProcessTimes.restype = wt.BOOL
k32.GetProcessTimes.argtypes = [wt.HANDLE, ctypes.POINTER(FILETIME), ctypes.POINTER(FILETIME), ctypes.POINTER(FILETIME), ctypes.POINTER(FILETIME)]
k32.QueryFullProcessImageNameW.restype = wt.BOOL
k32.QueryFullProcessImageNameW.argtypes = [wt.HANDLE, wt.DWORD, wt.LPWSTR, ctypes.POINTER(wt.DWORD)]
psapi.EnumProcesses.restype = wt.BOOL
psapi.EnumProcesses.argtypes = [ctypes.POINTER(wt.DWORD), wt.DWORD, ctypes.POINTER(wt.DWORD)]

PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
PROCESS_QUERY_INFORMATION = 0x0400


def ft_val(ft):
    return (ft.hi << 32) | ft.lo


def sys_times():
    idle, kernel, user = FILETIME(), FILETIME(), FILETIME()
    if not k32.GetSystemTimes(ctypes.byref(idle), ctypes.byref(kernel), ctypes.byref(user)):
        return None
    return ft_val(idle), ft_val(kernel), ft_val(user)


def avail_mb():
    m = MEMORYSTATUSEX()
    m.dwLength = ctypes.sizeof(MEMORYSTATUSEX)
    if not k32.GlobalMemoryStatusEx(ctypes.byref(m)):
        return -1
    return int(m.ullAvailPhys // (1024 * 1024))


def proc_cpu_and_name(pid):
    h = k32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, int(pid))
    if not h:
        return None, None
    try:
        c, e, kt, ut = FILETIME(), FILETIME(), FILETIME(), FILETIME()
        if not k32.GetProcessTimes(h, ctypes.byref(c), ctypes.byref(e), ctypes.byref(kt), ctypes.byref(ut)):
            return None, None
        n = wt.DWORD(1024)
        buf = ctypes.create_unicode_buffer(1024)
        name = ""
        if k32.QueryFullProcessImageNameW(h, 0, buf, ctypes.byref(n)):
            name = os.path.basename(buf.value)
        return ft_val(kt) + ft_val(ut), name
    finally:
        k32.CloseHandle(h)


def enum_pids():
    arr = (wt.DWORD * 4096)()
    needed = wt.DWORD(0)
    if not psapi.EnumProcesses(arr, ctypes.sizeof(arr), ctypes.byref(needed)):
        return []
    n = needed.value // ctypes.sizeof(wt.DWORD)
    return [int(arr[i]) for i in range(n) if arr[i] != 0]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--interval", type=float, default=0.5)
    ap.add_argument("--max-seconds", type=float, default=3600.0)
    args = ap.parse_args()

    cores = os.cpu_count() or 1
    prev_sys = sys_times()
    prev_wall = time.perf_counter()
    prev_proc = {}
    for pid in enum_pids():
        cpu, name = proc_cpu_and_name(pid)
        if cpu is not None:
            prev_proc[pid] = (cpu, name or "?")
    t_end = time.time() + args.max_seconds
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    while time.time() < t_end:
        time.sleep(args.interval)
        now_wall = time.perf_counter()
        cur_sys = sys_times()
        wall100ns = (now_wall - prev_wall) * 1e7
        total_pct = 0.0
        if prev_sys and cur_sys and wall100ns > 0:
            di = cur_sys[0] - prev_sys[0]
            dk = (cur_sys[1] - prev_sys[1]) + (cur_sys[2] - prev_sys[2])
            if dk > 0:
                total_pct = max(0.0, min(100.0, 100.0 * (1.0 - float(di) / float(dk))))
        cur_proc = {}
        for pid in enum_pids():
            cpu, name = proc_cpu_and_name(pid)
            if cpu is not None:
                cur_proc[pid] = (cpu, name or "?")
        llama_pct = 0.0
        llama_n = 0
        others = []
        for pid, (cpu, name) in cur_proc.items():
            if pid in prev_proc:
                dcpu = cpu - prev_proc[pid][0]
                pct = max(0.0, 100.0 * float(dcpu) / wall100ns / float(cores)) if wall100ns > 0 else 0.0
                if name.lower() == "llama-server.exe":
                    llama_pct += pct
                    llama_n += 1
                elif pct > 10.0:
                    others.append({"name": name, "pid": pid, "cpu_pct": round(pct, 1)})
        others.sort(key=lambda x: -x["cpu_pct"])
        rec = {
            "t": int(time.time() * 1000), "total_cpu_pct": round(total_pct, 1), "avail_mb": avail_mb(),
            "llama_cpu_pct": round(llama_pct, 1), "llama_procs": llama_n, "top": others[:5],
            "procs": len(cur_proc), "cores": cores,
        }
        try:
            with open(args.out, "a", encoding="utf-8") as f:
                f.write(json.dumps(rec, ensure_ascii=False) + "\n")
        except Exception:
            pass
        prev_sys = cur_sys
        prev_wall = now_wall
        prev_proc = cur_proc
    return 0


if __name__ == "__main__":
    sys.exit(main())