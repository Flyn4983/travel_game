extends Node3D
## 数字人验证（M1-G）：GLB 数字人 + ARKit blendshape 表情驱动
##
## 验证：① facecap.glb（RPM 头模，52 morph）导入与 blendshape 枚举
##       ② RPM 旧命名 → ARKit 标准名归一
##       ③ 情绪预设（excited/sad/surprise）写入与读回
##       ④ 眨眼循环动画 + 截图留证
## 真实设备接线：XRFaceTracker(OpenXR) 权重 → 同一 apply_arkit_weights 路径（本机无头显，用预设模拟）
## 运行：Godot --path client-godot res://tests/avatar_test.tscn

const SHOT_PATH := "res://_avatar_test_shot.png"
const GLB_PATH := "res://assets/digital_human/facecap_godot.glb"

var frames := 0
var ok := true
var face_meshes: Array[MeshInstance3D] = []
var arkit_map := {}  # arkit名 -> [{mesh, idx}]


func _ready() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.16, 0.15, 0.14)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(1, 1, 1)
	e.ambient_light_energy = 1.0
	env.environment = e
	add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-25, -25, 0)
	add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-10, 160, 0)
	fill.light_energy = 0.5
	add_child(fill)

	var glb: PackedScene = load(GLB_PATH)
	if glb == null:
		print("[avatar-test] FAIL: 无法加载 ", GLB_PATH)
		ok = false
		return
	var model := glb.instantiate()
	add_child(model)

	var cam := Camera3D.new()
	add_child(cam)
	cam.current = true
	cam.position = Vector3(0, 0.02, 1.7)
	cam.look_at(Vector3(0, 0.02, 0))

	# 枚举含 blendshape 的网格，建立 ARKit 名 → (mesh, idx) 映射
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or m.mesh.get_blend_shape_count() == 0:
			continue
		face_meshes.append(m)
		for i in m.mesh.get_blend_shape_count():
			var arkit := DigitalHumanExpression.normalize_name(m.mesh.get_blend_shape_name(i))
			if not arkit_map.has(arkit):
				arkit_map[arkit] = []
			arkit_map[arkit].append({"mesh": m, "idx": i})
	print("[avatar-test] 含 blendshape 的网格数=", face_meshes.size(),
			" 归一后 ARKit 覆盖=", arkit_map.size(), "/52")
	if face_meshes.is_empty():
		print("[avatar-test] FAIL: 未找到 blendshape 网格")
		ok = false
		return
	if arkit_map.size() < 50:
		print("[avatar-test] FAIL: ARKit 覆盖不足（%d/52）" % arkit_map.size())
		ok = false
		return

	# ②③ 情绪预设写入 + 读回断言
	_check_apply("excited")
	_check_apply("sad")
	_check_apply("surprise")
	_check_apply("neutral")
	if ok:
		print("[avatar-test] 情绪预设写入/读回 全部通过")


func _check_apply(emotion: String) -> void:
	var weights := DigitalHumanExpression.preset(emotion)
	apply_arkit_weights(weights)
	for arkit in weights.keys():
		if not arkit_map.has(arkit):
			continue
		var entry: Dictionary = arkit_map[arkit][0]
		var got: float = (entry["mesh"] as MeshInstance3D).get_blend_shape_value(entry["idx"])
		if absf(got - float(weights[arkit])) > 0.01:
			print("[avatar-test] FAIL: %s 权重 %s 读回 %s" % [emotion, weights[arkit], got])
			ok = false
			return
	print("  ✓ %s 预设 %d 项 blendshape 写入读回一致" % [emotion, weights.size()])


## 统一驱动入口：ARKit 权重字典 → 所有 face 网格（真实设备接 XRFaceTracker，本机接预设/LLM 情绪）
func apply_arkit_weights(weights: Dictionary) -> void:
	for mesh_key in arkit_map.keys():
		var w: float = float(weights.get(mesh_key, 0.0))
		for entry in arkit_map[mesh_key]:
			(entry["mesh"] as MeshInstance3D).set_blend_shape_value(entry["idx"], w)


func _process(_delta: float) -> void:
	if not ok:
		get_tree().quit(1)
		return
	frames += 1
	# 眨眼循环：0→1→0（模拟 XRFaceTracker 实时流）
	var phase := fmod(frames / 45.0, 1.0)
	var blink := 1.0 - absf(phase * 2.0 - 1.0)
	apply_arkit_weights(DigitalHumanExpression.preset("excited"))
	apply_arkit_weights({"eyeBlinkLeft": blink, "eyeBlinkRight": blink})
	if frames == 30:
		var img := get_viewport().get_texture().get_image()
		img.save_png(SHOT_PATH)
		print("[avatar-test] screenshot=", SHOT_PATH, " size=", img.get_size())
		print("[avatar-test] PASS")
		get_tree().quit(0)
	elif frames > 300:
		print("[avatar-test] FAIL: 超时")
		get_tree().quit(1)
