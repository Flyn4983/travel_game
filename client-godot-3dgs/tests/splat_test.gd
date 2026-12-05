extends Node3D
## GDGS 3.3.0 插件实测（M1-G 3DGS 选型）
## 验证：.compressed.ply 导入 → GaussianSplatNode 渲染（Raster 后端 / Compatibility）→ 截图留证
## 运行：
##   1) Godot --headless --path client-godot-3dgs --import   （导入 splat 资源）
##   2) Godot --path client-godot-3dgs                       （窗口运行 30 帧后自动截图退出）

const SHOT_PATH := "res://_splat_test_shot.png"
const BG_COLOR := Color(0.2, 0.25, 0.3)
const SAMPLE_FRAMES := 30

var frames := 0
var ok := true
var res: GaussianResource


func _ready() -> void:
	res = load("res://assets/demo.compressed.ply")
	if res == null:
		print("[gdgs-test] FAIL: 无法加载 splat 资源（未先跑 --import？）")
		ok = false
		return
	print("[gdgs-test] point_count=", res.point_count)
	print("[gdgs-test] aabb=", res.aabb)
	print("[gdgs-test] xyz len=", res.xyz.size())
	if res.point_count <= 0:
		print("[gdgs-test] FAIL: point_count 为 0")
		ok = false
		return

	var node := GaussianSplatNode.new()
	node.gaussian = res
	add_child(node)
	print("[gdgs-test] GaussianSplatNode 已创建并赋资源")

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = BG_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(1, 1, 1)
	e.ambient_light_energy = 1.0
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	add_child(sun)

	var cam := Camera3D.new()
	add_child(cam)
	cam.current = true
	var c := res.aabb.get_center()
	var ext := res.aabb.size.length()
	cam.position = c + Vector3(ext * 0.6, ext * 0.35, ext * 0.85)
	cam.look_at(c)


func _process(_delta: float) -> void:
	if not ok:
		get_tree().quit(1)
		return
	frames += 1
	if frames == SAMPLE_FRAMES:
		var img := get_viewport().get_texture().get_image()
		img.save_png(SHOT_PATH)
		# 像素统计：与背景色差异明显的像素占比（验证 splat 真的渲染出来了）
		var total := 0
		var diff := 0
		var w := img.get_width()
		var h := img.get_height()
		for i in range(0, w * h, 37):
			total += 1
			var px := img.get_pixel(i % w, i / w)
			var dist: float = absf(px.r - BG_COLOR.r) + absf(px.g - BG_COLOR.g) \
					+ absf(px.b - BG_COLOR.b)
			if dist > 0.08:
				diff += 1
		var ratio: float = float(diff) / float(max(total, 1))
		print("[gdgs-test] screenshot=", SHOT_PATH, " size=", img.get_size(),
				" 非背景像素比=%.1f%%" % (ratio * 100.0))
		if ratio < 0.05:
			print("[gdgs-test] FAIL: 画面几乎全是背景，splat 未渲染")
			ok = false
		if ok:
			print("[gdgs-test] PASS")
		get_tree().quit(0 if ok else 1)
	elif frames > 300:
		print("[gdgs-test] FAIL: 超时未完成")
		get_tree().quit(1)
