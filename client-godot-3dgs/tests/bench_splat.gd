extends SceneTree
## P2.1 大场景 splat 压测：N 实例 × 271k 高斯，窗口渲染 + 相机环绕，帧时统计。
## 用法：
##   1) 先确保 assets/demo.compressed.ply 已导入（跑过 --import）
##   2) Godot_console.exe --path client-godot-3dgs --resolution 1280x720 \
##        --script tests/bench_splat.gd -- --instances 4 --frames 240
## 输出：帧时 avg/median/p95/max + FPS + 截图，供 docs/benchmark.md 汇总

var total_frames := 240
var warmup := 30
var frame_ms: PackedFloat32Array = []
var t_prev := 0.0
var cam: Camera3D
var running := false


func _initialize() -> void:
	var instances := 1
	var args := OS.get_cmdline_user_args()
	var i := args.find("--instances")
	if i >= 0 and i + 1 < args.size():
		instances = maxi(1, int(args[i + 1]))
	i = args.find("--frames")
	if i >= 0 and i + 1 < args.size():
		total_frames = maxi(60, int(args[i + 1]))

	var res: GaussianResource = load("res://assets/demo.compressed.ply")
	if res == null or res.point_count <= 0:
		print("[bench] FAIL: splat 资源不可用")
		quit(1)
		return
	var pc: int = res.point_count
	print("[bench] 单实例点数=%d 实例数=%d 总计≈%.2fM" % [pc, instances, pc * instances / 1000000.0])

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.2, 0.25, 0.3)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(1, 1, 1)
	env.environment = e
	root.add_child(env)

	var ext: float = maxf(res.aabb.size.length(), 1.0)
	var c := res.aabb.get_center()
	# 网格铺开实例，模拟大场景多点分布
	for k in range(instances):
		var node := GaussianSplatNode.new()
		node.gaussian = res
		var col := k % 4
		var row := k / 4
		node.position = Vector3((col - 1.5) * ext * 1.3, 0, (row - (instances - 1) / 8.0) * ext * 1.3)
		root.add_child(node)

	cam = Camera3D.new()
	root.add_child(cam)
	cam.current = true
	cam.position = c + Vector3(0, ext * 0.8, ext * (1.2 + instances / 4.0))
	cam.look_at(c)

	running = true
	t_prev = Time.get_ticks_msec() / 1000.0
	print("[bench] warmup=%d frames=%d 分辨率=%s" % [warmup, total_frames,
			str(root.get_viewport().get_size())])


func _process(_delta: float) -> bool:
	if not running:
		return false
	var t := Time.get_ticks_msec() / 1000.0
	frame_ms.append((t - t_prev) * 1000.0)
	t_prev = t
	# 相机缓慢环绕，制造持续 GPU 压力
	if cam != null:
		var ang := t * 0.25
		var r := 6.0
		cam.position = Vector3(sin(ang) * r, 2.0, cos(ang) * r)
		cam.look_at(Vector3.ZERO)
	if frame_ms.size() >= total_frames + warmup:
		_finish()
		return true
	return false


func _finish() -> void:
	var data := frame_ms.slice(warmup)
	data.sort()
	var n := data.size()
	var sum := 0.0
	for v in data:
		sum += v
	var avg := sum / n
	var p95: float = data[int(n * 0.95) - 1]
	var med: float = data[n / 2]
	print("[bench-RESULT] frames=%d avg_ms=%.2f median_ms=%.2f p95_ms=%.2f max_ms=%.2f avg_fps=%.1f"
			% [n, avg, med, p95, data[n - 1], 1000.0 / maxf(avg, 0.01)])
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("res://_bench_shot.png")
	print("[bench] shot saved")
	quit(0)
