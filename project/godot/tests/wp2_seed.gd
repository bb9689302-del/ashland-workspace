extends SceneTree
## WP2 第二轮回放前的"预置行"：用最终版写入器向真实日志写入 3 行种子，
## 供 wp2_log_verify.gd 校验 10 分钟连跑为"只追加、无覆盖"（种子头原样保留）。
## 运行：Godot --headless --path project/godot --script res://tests/wp2_seed.gd

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var w := FrameworkLogWriter.new()
	root.add_child(w)
	var ok1: bool = w.write_row("proc", "system", "presoak_seed_1", "rule", 0, 0, 0, "ok")
	var ok2: bool = w.write_row("input", "player", "presoak_seed_2", "rule", 0, 0, 0, "ok")
	var ok3: bool = w.write_row("action", "partner", "tree_01", "macro", 0, 0, 0, "ok")
	var path: String = w.current_path
	var n: int = w.lines_written
	w.close()
	print("== WP2 SEED: %s（rows=%d file=%s）==" % ["PASS" if (ok1 and ok2 and ok3) else "FAIL", n, path])
	quit(0 if (ok1 and ok2 and ok3) else 1)