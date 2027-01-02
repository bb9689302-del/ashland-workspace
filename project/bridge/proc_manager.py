#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""烬土 S0 · WP3 / D4 —— bridge/proc_manager.py（子进程管理器 / 监督进程，仅依赖 Python 3 标准库与 Win32 API）

由主进程（Godot 的 res://bridge/proc_manager.gd）通过 OS.execute_with_pipe 拉起，stdin/stdout 走 JSON Lines 协议：

  stdin  <- {"cmd":"start","exe":"<abs llama-server.exe>","args":[...],"cwd":"<abs runtime/>",
             "pid_file":"<abs runtime/llama.pid>","api_key":"<一次性随机 token>"}
            {"cmd":"stop","grace_ms":3000}
            {"cmd":"exit"}
  stdout -> {"event":"orphan_cleanup","action":"no_pidfile|stale_pidfile_removed|killed_orphan|mismatch_keep_process",...}
            {"event":"spawned","pid":<int>}
            {"event":"handshake","pid":<int>,"port":<int>,"cwd":...,"exe":...,"argv":[...],"create_time":...,"startup_ms":<int>,"listen_line":...}
            {"event":"child_exit","pid":<int>,"code":<int|null>,"after_handshake":<bool>}
            {"event":"stopped","pid":<int>,"how":"graceful|forced|none","ms":<int>}
            {"event":"error","message":...}
  stderr -> 仅监督进程自身诊断（不承载协议）。

契约落点（施工单 §2.3 / 技术路线 §3）：
  1. 拉起：子进程工作目录 = cwd（runtime/）；CREATE_NEW_CONSOLE + STARTF_USESHOWWINDOW/SW_HIDE
     （子进程有一个隐藏控制台：无可见窗口、MainWindowHandle=0、不进任务栏）。
     端口行从子进程输出解析：本构建 llama-server 把日志写在 stderr（stdout 为空），故 stdout+stderr 合并成一路读取，
     正则 r"listening on http://<host>:<port>" 取系统分配的端口。
  2. 握手：一次性 token 仅经内存传递（stdin JSON → 子进程环境变量 LLAMA_API_KEY，不进 argv、不落盘、不回显），
     子进程用 --api-key/LLAMA_API_KEY 对请求头 Authorization: Bearer <token> 做校验。
  3. 退出：优雅 = taskkill（不带 /F，向目标投递控制台终止事件，退出码 0xC000013A = STATUS_CONTROL_C_EXIT，
     是 Windows 上 SIGTERM 的对等物）→ 等 grace_ms → 仍存活则 TerminateProcess 强杀。
  4. llama.pid 写 "PID|创建时间(UTC ISO8601 毫秒)|可执行路径"；启动前拿现进程的创建时间与映像路径做三项比对，
     全中才判定为己方孤儿并清理；任何一项不符（PID 被复用）绝不杀，只删过期 pid 文件并报告 mismatch。
  5. Job Object（JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE）：监督进程或主进程被强杀 → 句柄关闭 → 子进程由内核连带终止，
     不产生孤儿；主进程被强杀时监督进程的 stdin 收到 EOF → 立即强杀子进程 + 删 llama.pid + 退出。
"""

import ctypes
import ctypes.wintypes as wt
import json
import os
import re
import subprocess
import sys
import threading
import time
from collections import deque
from datetime import datetime, timezone

CREATE_NO_WINDOW = 0x08000000
CREATE_NEW_CONSOLE = 0x00000010
JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = 0x00002000
JobObjectExtendedLimitInformation = 9
PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
PROCESS_TERMINATE = 0x0001
PROCESS_SET_INFORMATION = 0x0200
BELOW_NORMAL_PRIORITY_CLASS = 0x00004000
PRIORITY_CLASS_NAMES = {0x40: "idle", 0x4000: "below_normal", 0x20: "normal", 0x8000: "above_normal", 0x80: "high", 0x100: "realtime"}
STILL_ACTIVE = 259
CTRL_BREAK_EVENT = 1

LISTEN_RE = re.compile(r"listening on http://(?:[^\s/:]+|\[[0-9a-fA-F:]+\]):(\d+)")

k32 = ctypes.WinDLL("kernel32", use_last_error=True)

k32.OpenProcess.restype = wt.HANDLE
k32.OpenProcess.argtypes = [wt.DWORD, wt.BOOL, wt.DWORD]
k32.CloseHandle.restype = wt.BOOL
k32.CloseHandle.argtypes = [wt.HANDLE]
k32.TerminateProcess.restype = wt.BOOL
k32.TerminateProcess.argtypes = [wt.HANDLE, wt.UINT]
k32.GetExitCodeProcess.restype = wt.BOOL
k32.GetExitCodeProcess.argtypes = [wt.HANDLE, ctypes.POINTER(wt.DWORD)]
k32.GetProcessTimes.restype = wt.BOOL
k32.GetProcessTimes.argtypes = [wt.HANDLE, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p]
k32.QueryFullProcessImageNameW.restype = wt.BOOL
k32.QueryFullProcessImageNameW.argtypes = [wt.HANDLE, wt.DWORD, wt.LPWSTR, ctypes.POINTER(wt.DWORD)]
k32.CreateJobObjectW.restype = wt.HANDLE
k32.CreateJobObjectW.argtypes = [ctypes.c_void_p, wt.LPCWSTR]
k32.SetInformationJobObject.restype = wt.BOOL
k32.SetInformationJobObject.argtypes = [wt.HANDLE, ctypes.c_int, ctypes.c_void_p, wt.DWORD]
k32.AssignProcessToJobObject.restype = wt.BOOL
k32.AssignProcessToJobObject.argtypes = [wt.HANDLE, wt.HANDLE]
k32.AttachConsole.restype = wt.BOOL
k32.AttachConsole.argtypes = [wt.DWORD]
k32.FreeConsole.restype = wt.BOOL
k32.FreeConsole.argtypes = []
k32.GenerateConsoleCtrlEvent.restype = wt.BOOL
k32.GenerateConsoleCtrlEvent.argtypes = [wt.DWORD, wt.DWORD]
k32.SetConsoleCtrlHandler.restype = wt.BOOL
k32.SetConsoleCtrlHandler.argtypes = [ctypes.c_void_p, wt.BOOL]
k32.SetPriorityClass.restype = wt.BOOL
k32.SetPriorityClass.argtypes = [wt.HANDLE, wt.DWORD]
k32.GetPriorityClass.restype = wt.DWORD
k32.GetPriorityClass.argtypes = [wt.HANDLE]


class FILETIME(ctypes.Structure):
    _fields_ = [("dwLowDateTime", wt.DWORD), ("dwHighDateTime", wt.DWORD)]


class JOBOBJECT_BASIC_LIMIT_INFORMATION(ctypes.Structure):
    _fields_ = [
        ("PerProcessUserTimeLimit", ctypes.c_int64),
        ("PerJobUserTimeLimit", ctypes.c_int64),
        ("LimitFlags", wt.DWORD),
        ("MinimumWorkingSetSize", ctypes.c_size_t),
        ("MaximumWorkingSetSize", ctypes.c_size_t),
        ("ActiveProcessLimit", wt.DWORD),
        ("Affinity", ctypes.c_size_t),
        ("PriorityClass", wt.DWORD),
        ("SchedulingClass", wt.DWORD),
    ]


class IO_COUNTERS(ctypes.Structure):
    _fields_ = [
        ("ReadOperationCount", ctypes.c_uint64),
        ("WriteOperationCount", ctypes.c_uint64),
        ("OtherOperationCount", ctypes.c_uint64),
        ("ReadTransferCount", ctypes.c_uint64),
        ("WriteTransferCount", ctypes.c_uint64),
        ("OtherTransferCount", ctypes.c_uint64),
    ]


class JOBOBJECT_EXTENDED_LIMIT_INFORMATION(ctypes.Structure):
    _fields_ = [
        ("BasicLimitInformation", JOBOBJECT_BASIC_LIMIT_INFORMATION),
        ("IoInfo", IO_COUNTERS),
        ("ProcessMemoryLimit", ctypes.c_size_t),
        ("JobMemoryLimit", ctypes.c_size_t),
        ("PeakProcessMemoryUsed", ctypes.c_size_t),
        ("PeakJobMemoryUsed", ctypes.c_size_t),
    ]


# ------------------------------------------------------------------ 进程查询 / 终止

def get_creation_ms(pid):
    """进程创建时间（自 1601 起的 FILETIME 毫秒整数）；进程不存在/已退出/无权访问 → None。"""
    h = k32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, int(pid))
    if not h:
        return None
    try:
        code = wt.DWORD(0)
        if not k32.GetExitCodeProcess(h, ctypes.byref(code)):
            return None
        if code.value != STILL_ACTIVE:
            return None
        ft = FILETIME()
        ft_e = FILETIME()
        ft_k = FILETIME()
        ft_u = FILETIME()
        if not k32.GetProcessTimes(h, ctypes.byref(ft), ctypes.byref(ft_e), ctypes.byref(ft_k), ctypes.byref(ft_u)):
            return None
        v = (int(ft.dwHighDateTime) << 32) | int(ft.dwLowDateTime)
        if v == 0:
            return None
        return v // 10000
    finally:
        k32.CloseHandle(h)


def ms_to_iso(ms):
    """FILETIME 毫秒（1601 起）→ UTC ISO8601 毫秒串 'YYYY-MM-DDTHH:MM:SS.mmmZ'。"""
    unix_ms = int(ms) - 11644473600000
    sec = unix_ms // 1000
    msec = unix_ms % 1000
    return datetime.fromtimestamp(sec, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S") + ".%03dZ" % msec


def get_creation_iso(pid):
    ms = get_creation_ms(pid)
    return None if ms is None else ms_to_iso(ms)


def get_image_path(pid):
    h = k32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, int(pid))
    if not h:
        return None
    try:
        n = wt.DWORD(32768)
        buf = ctypes.create_unicode_buffer(32768)
        if not k32.QueryFullProcessImageNameW(h, 0, buf, ctypes.byref(n)):
            return None
        return buf.value
    finally:
        k32.CloseHandle(h)


def process_alive(pid):
    return get_creation_ms(pid) is not None


def terminate_pid(pid, wait_ms=3000):
    """强杀指定 pid（TerminateProcess），等它消失；返回是否成功。"""
    h = k32.OpenProcess(PROCESS_TERMINATE, False, int(pid))
    if not h:
        return not process_alive(pid)
    try:
        ok = bool(k32.TerminateProcess(h, 1))
    finally:
        k32.CloseHandle(h)
    t0 = time.monotonic()
    while time.monotonic() - t0 < wait_ms / 1000.0:
        if not process_alive(pid):
            break
        time.sleep(0.02)
    return not process_alive(pid)


def _norm(path):
    return os.path.normcase(os.path.normpath(os.path.abspath(path))) if path else ""


def set_below_normal_priority(pid):
    """WP4 返工（D5 复核 FAIL）：把 llama-server 进程优先级调为 BELOW_NORMAL_PRIORITY_CLASS。
    走 OpenProcess(PROCESS_SET_INFORMATION) 拿到该子进程的句柄 → SetPriorityClass → GetPriorityClass 回读确认；
    避免 llama-server 与 Godot 主线程/渲染线程同优先级抢核导致长帧。返回 {requested, ok, before, after, after_name}。"""
    res = {"requested": "below_normal", "ok": False, "before": None, "after": None, "after_name": ""}
    # 同时要 SET_INFORMATION（SetPriorityClass）与 QUERY_LIMITED_INFORMATION（GetPriorityClass 回读）；
    # 只开 SET_INFORMATION 时 GetPriorityClass 返回 0（首跑实测 after=0 → 红测 S0_WP4_run3_priority_readback_0）
    h = k32.OpenProcess(PROCESS_SET_INFORMATION | PROCESS_QUERY_LIMITED_INFORMATION, False, int(pid))
    if not h:
        res["error"] = "open_failed_%d" % ctypes.get_last_error()
        return res
    try:
        before = int(k32.GetPriorityClass(h))
        ok = bool(k32.SetPriorityClass(h, BELOW_NORMAL_PRIORITY_CLASS))
        err = ctypes.get_last_error() if not ok else 0
        after = int(k32.GetPriorityClass(h))
        res.update({"ok": ok, "before": before, "before_name": PRIORITY_CLASS_NAMES.get(before, str(before)),
                    "after": after, "after_name": PRIORITY_CLASS_NAMES.get(after, str(after))})
        if not ok:
            res["error"] = "set_failed_%d" % err
    finally:
        k32.CloseHandle(h)
    return res


# ------------------------------------------------------------------ 输出 / 输入

_out_lock = threading.Lock()


def emit(ev):
    line = json.dumps(ev, ensure_ascii=False, separators=(",", ":"))
    with _out_lock:
        try:
            sys.stdout.write(line + "\n")
            sys.stdout.flush()
        except Exception:
            pass


def diag(msg):
    try:
        sys.stderr.write("[proc_manager %s] %s\n" % (time.strftime("%H:%M:%S"), msg))
        sys.stderr.flush()
    except Exception:
        pass


# ------------------------------------------------------------------ 监督进程主体

class Supervisor:
    def __init__(self):
        self.job = k32.CreateJobObjectW(None, None)
        self.job_ok = False
        if self.job:
            info = JOBOBJECT_EXTENDED_LIMIT_INFORMATION()
            info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
            ok = k32.SetInformationJobObject(self.job, JobObjectExtendedLimitInformation, ctypes.byref(info), ctypes.sizeof(info))
            self.job_ok = bool(ok)
        self.proc = None
        self.child_pid = None
        self.pid_file = None
        self.cwd = None
        self.ring = deque(maxlen=200)
        self.last_priority = {}

    # ---- 孤儿清理（llama.pid 三项比对）
    def cleanup_orphan(self, pid_file):
        if not pid_file or not os.path.exists(pid_file):
            return {"action": "no_pidfile"}
        try:
            with open(pid_file, "r", encoding="utf-8", errors="replace") as f:
                txt = f.read().strip()
        except Exception as e:
            return {"action": "no_pidfile", "reason": "unreadable: %r" % (e,)}
        parts = txt.split("|")
        if len(parts) != 3:
            self._remove_pid_file(pid_file)
            return {"action": "stale_pidfile_removed", "reason": "malformed", "raw": txt[:120]}
        try:
            pid = int(parts[0].strip())
        except Exception:
            self._remove_pid_file(pid_file)
            return {"action": "stale_pidfile_removed", "reason": "bad_pid", "raw": txt[:120]}
        ct_file = parts[1].strip()
        exe_file = parts[2].strip()
        actual_ms = get_creation_ms(pid)
        if actual_ms is None:
            self._remove_pid_file(pid_file)
            return {"action": "stale_pidfile_removed", "reason": "pid_not_alive", "pid": pid, "pidfile_create_time": ct_file}
        actual_iso = ms_to_iso(actual_ms)
        actual_exe = get_image_path(pid) or ""
        ct_match = (actual_iso == ct_file)
        exe_match = (_norm(actual_exe) == _norm(exe_file)) and exe_file != ""
        if ct_match and exe_match:
            killed = terminate_pid(pid, 3000)
            self._remove_pid_file(pid_file)
            return {"action": "killed_orphan", "pid": pid, "create_time": actual_iso, "exe": actual_exe, "killed": killed}
        # PID 被复用（创建时间或映像路径不符）→ 绝不杀别的进程，只清过期 pid 文件
        self._remove_pid_file(pid_file)
        return {
            "action": "mismatch_keep_process", "pid": pid,
            "pidfile_create_time": ct_file, "actual_create_time": actual_iso,
            "pidfile_exe": exe_file, "actual_exe": actual_exe,
            "ct_match": ct_match, "exe_match": exe_match,
        }

    def _remove_pid_file(self, pid_file, only_pid=None):
        try:
            if not os.path.exists(pid_file):
                return
            if only_pid is not None:
                with open(pid_file, "r", encoding="utf-8", errors="replace") as f:
                    head = f.read().strip().split("|")[0]
                if head != str(only_pid):
                    return
            os.remove(pid_file)
        except Exception as e:
            diag("remove pid file failed: %r" % (e,))

    # ---- start
    def cmd_start(self, cmd):
        if self.proc is not None and self.proc.poll() is None:
            emit({"event": "error", "message": "already running pid=%s" % self.proc.pid})
            return
        exe = cmd["exe"]
        args = list(cmd.get("args", []))
        self.cwd = cmd["cwd"]
        self.pid_file = cmd.get("pid_file") or None
        api_key = cmd.get("api_key", "")

        rep = self.cleanup_orphan(self.pid_file)
        emit(dict({"event": "orphan_cleanup"}, **rep))

        env = os.environ.copy()
        env.pop("LLAMA_API_KEY", None)
        if api_key:
            env["LLAMA_API_KEY"] = api_key

        t0 = time.perf_counter()
        try:
            # CREATE_NEW_CONSOLE + STARTF_USESHOWWINDOW/SW_HIDE：子进程拥有自己的"隐藏控制台"（窗口不可见、不进任务栏），
            # 从而优雅退出可用 AttachConsole(pid) + GenerateConsoleCtrlEvent(CTRL_BREAK_EVENT) 投递（CREATE_NO_WINDOW 的进程无控制台，
            # AttachConsole 会失败 ERROR_INVALID_HANDLE=6，只能强杀）。
            si = subprocess.STARTUPINFO()
            si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
            si.wShowWindow = 0  # SW_HIDE
            p = subprocess.Popen(
                [exe] + args,
                cwd=self.cwd,
                env=env,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                creationflags=CREATE_NEW_CONSOLE,
                startupinfo=si,
                close_fds=True,
            )
        except Exception as e:
            emit({"event": "error", "message": "spawn failed: %r" % (e,)})
            return
        self.proc = p
        self.child_pid = p.pid
        job_assigned = False
        if self.job_ok:
            job_assigned = bool(k32.AssignProcessToJobObject(self.job, wt.HANDLE(int(p._handle))))
        ct = None
        for _ in range(50):
            ct = get_creation_iso(p.pid)
            if ct:
                break
            time.sleep(0.01)
        # WP4 返工：拿到 pid 后立即把 llama-server 调为 BELOW_NORMAL（失败不阻断启动，只随 spawned 事件上报）
        prio = set_below_normal_priority(p.pid)
        self.last_priority = prio
        exe_real = get_image_path(p.pid) or exe
        pid_file_written = False
        if self.pid_file:
            try:
                os.makedirs(os.path.dirname(self.pid_file), exist_ok=True)
                with open(self.pid_file, "w", encoding="utf-8", newline="\n") as f:
                    f.write("%d|%s|%s\n" % (p.pid, ct or "", exe_real))
                pid_file_written = True
            except Exception as e:
                diag("write pid file failed: %r" % (e,))
        emit({"event": "spawned", "pid": p.pid, "create_time": ct, "job_assigned": job_assigned, "pid_file_written": pid_file_written, "priority": prio})
        th = threading.Thread(target=self._pump, args=(p, p.pid, self.cwd, exe_real, [exe] + args, t0), daemon=True)
        th.start()

    def _pump(self, p, pid, cwd, exe_real, argv, t0):
        port = None
        try:
            for raw in iter(p.stdout.readline, b""):
                line = raw.decode("utf-8", "replace").rstrip("\r\n")
                self.ring.append(line)
                if port is None:
                    m = LISTEN_RE.search(line)
                    if m:
                        port = int(m.group(1))
                        emit({
                            "event": "handshake", "pid": pid, "port": port, "cwd": cwd,
                            "exe": exe_real, "argv": argv, "create_time": get_creation_iso(pid),
                            "startup_ms": int((time.perf_counter() - t0) * 1000), "listen_line": line.strip(),
                        })
        except Exception as e:
            diag("pump error: %r" % (e,))
        try:
            code = p.wait(timeout=5)
        except Exception:
            code = None
        emit({"event": "child_exit", "pid": pid, "code": code, "after_handshake": port is not None})

    # ---- stop：优雅 → grace_ms → 强杀
    def cmd_stop(self, cmd):
        grace_ms = int(cmd.get("grace_ms", 3000))
        p = self.proc
        if p is None:
            if self.pid_file:
                self._remove_pid_file(self.pid_file)
            emit({"event": "stopped", "pid": None, "how": "none", "ms": 0, "grace_detail": {}})
            return
        pid = p.pid
        t0 = time.perf_counter()
        how = "forced"
        grace_detail = {}
        if p.poll() is None:
            if grace_ms > 0:
                g_ok, grace_detail = self._graceful_stop(pid, p, grace_ms)
                if g_ok:
                    how = "graceful"
            if how != "graceful":
                try:
                    terminate_pid(pid, 3000)  # 强杀：TerminateProcess
                except Exception as e:
                    diag("force kill failed: %r" % (e,))
                try:
                    p.wait(timeout=3)
                except Exception:
                    pass
                how = "forced"
        else:
            how = "already_exited"
        if self.pid_file:
            self._remove_pid_file(self.pid_file, only_pid=pid)
        exit_code = None
        try:
            exit_code = p.poll()
        except Exception:
            pass
        emit({"event": "stopped", "pid": pid, "how": how, "ms": int((time.perf_counter() - t0) * 1000),
              "exit_code": exit_code, "grace_detail": grace_detail})

    def _graceful_stop(self, pid, p, grace_ms):
        """Windows 上 SIGTERM 的对等物：taskkill（不带 /F）向目标进程投递控制台终止事件
        （实测退出码 -1073741510 = 0xC000013A STATUS_CONTROL_C_EXIT），随后等 grace_ms；未退出 → 交回调用方强杀。
        返回 (exited: bool, detail: dict)。"""
        detail = {}
        t0 = time.perf_counter()
        try:
            r = subprocess.run(["taskkill", "/PID", str(pid)], capture_output=True, timeout=5, creationflags=CREATE_NO_WINDOW)
            detail["taskkill_rc"] = r.returncode
            detail["taskkill_out"] = (r.stdout or b"").decode("mbcs", "replace").strip()[:200]
        except Exception as e:
            detail["taskkill_error"] = repr(e)
        try:
            p.wait(timeout=grace_ms / 1000.0)
            detail["exited_after_ms"] = int((time.perf_counter() - t0) * 1000)
            return True, detail
        except subprocess.TimeoutExpired:
            detail["waited_ms"] = int((time.perf_counter() - t0) * 1000)
            return False, detail

    # ---- 主进程消失 / exit：立即清理，绝不留孤儿
    def abort_all(self):
        p = self.proc
        try:
            if p is not None and p.poll() is None:
                terminate_pid(p.pid, 2000)
        except Exception:
            pass
        try:
            if self.job:
                k32.CloseHandle(self.job)  # KILL_ON_JOB_CLOSE：内核连带终止作业内全部进程
        except Exception:
            pass
        if self.pid_file and p is not None:
            self._remove_pid_file(self.pid_file, only_pid=p.pid)
        try:
            if p is not None:
                p.wait(timeout=2)
        except Exception:
            pass


def main():
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace", newline="\n")
        sys.stdin.reconfigure(encoding="utf-8", errors="replace")
        sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass
    sup = Supervisor()
    diag("supervisor started pid=%d job_ok=%s" % (os.getpid(), sup.job_ok))
    emit({"event": "supervisor_ready", "supervisor_pid": os.getpid(), "job_ok": sup.job_ok})
    try:
        for raw in sys.stdin:
            raw = raw.strip()
            if not raw:
                continue
            try:
                cmd = json.loads(raw)
            except Exception as e:
                emit({"event": "error", "message": "bad json: %r" % (e,)})
                continue
            name = cmd.get("cmd")
            if name == "start":
                sup.cmd_start(cmd)
            elif name == "stop":
                sup.cmd_stop(cmd)
            elif name == "exit":
                sup.cmd_stop({"grace_ms": cmd.get("grace_ms", 3000)})
                break
            else:
                emit({"event": "error", "message": "unknown cmd: %r" % (name,)})
    except Exception as e:
        diag("stdin loop error: %r" % (e,))
    # stdin EOF = 主进程退出或被强杀 → 同一清理路径
    sup.abort_all()
    emit({"event": "supervisor_exit", "supervisor_pid": os.getpid()})
    return 0


if __name__ == "__main__":
    sys.exit(main())