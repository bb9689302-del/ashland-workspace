"""WP3 测试探针工具（独立于产品运行路径；只做进程信息查询与挂起模拟僵死）。
用法：
  python wp3_probe_tools.py ctime <pid>      # 进程创建时间 ISO（与监督进程同一实现）
  python wp3_probe_tools.py image <pid>      # 进程可执行路径
  python wp3_probe_tools.py suspend <pid>    # NtSuspendProcess 挂起（模拟僵死/无响应）
"""
import ctypes
import os
import sys
from ctypes import wintypes

sys.path.insert(0, os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "bridge")))
import proc_manager as pm  # noqa: E402


def main() -> int:
    cmd = sys.argv[1]
    pid = int(sys.argv[2])
    if cmd == "ctime":
        print(pm.get_creation_iso(pid))
    elif cmd == "image":
        print(pm.get_image_path(pid))
    elif cmd == "suspend":
        k = ctypes.WinDLL("kernel32", use_last_error=True)
        n = ctypes.WinDLL("ntdll")
        k.OpenProcess.restype = wintypes.HANDLE
        k.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
        h = k.OpenProcess(0x0800, False, pid)  # PROCESS_SUSPEND_RESUME
        n.NtSuspendProcess.argtypes = [wintypes.HANDLE]
        n.NtSuspendProcess.restype = ctypes.c_long
        print("status=%d handle=%s" % (n.NtSuspendProcess(h), h))
    else:
        print("unknown cmd", cmd)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())