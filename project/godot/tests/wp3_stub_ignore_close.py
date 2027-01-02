"""WP3 测试替身（不参与产品运行路径）：
用 GUI 子系统解释器 pythonw.exe 启动后没有控制台窗口 → taskkill（不带 /F，等价 SIGTERM 的优雅终止）对它无效
（taskkill 只能强杀）→ 用来实测监督进程「SIGTERM 等价 → 等满 grace_ms → 强杀」的强杀分支。
stdout 仿 llama-server 打印 listen 行，让监督进程走通握手。"""
import socket
import sys
import time

s = socket.socket()
s.bind(("127.0.0.1", 0))
s.listen(1)
print("listening on http://127.0.0.1:%d" % s.getsockname()[1], flush=True)
sys.stderr.write("wp3 stub: ignoring graceful termination (no console)\n")
sys.stderr.flush()
time.sleep(600)