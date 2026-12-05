extends SceneTree
## 生成式核心验证（M1-G）：AI 运行时生成 GDScript → 热载 → 构建场景
##
## 实测结论（Godot 4.7）：脚本存在存活实例时 reload() 会报
## "Cannot reload script while instances exist"，故热更新有两种合法模式：
##   A. 替换式：先 free 存活实例 → 修改 source_code → reload() → 重建
##   B. 并存式：每代代码用新的 GDScript 对象，旧实例继续跑旧代码（最安全）
## 运行：Godot_..._console.exe --headless --path client-godot --script tests/gen_hotload.gd

var fail_count := 0


func _initialize() -> void:
	print("[gen-hotload] v1：运行时生成代码（3 根柱子）…")
	var gd1 := GDScript.new()
	gd1.source_code = _make_code(3)
	_check(gd1.reload() == OK, "v1 源码 reload() 返回 OK")
	var inst1 = gd1.new()
	_check(inst1 is Node3D, "实例为 Node3D")
	inst1.build_scene()
	_check(inst1.get_child_count() == 3, "v1 构建出 3 个对象（实际 %d）" % inst1.get_child_count())
	_check(String(inst1.get_child(0).name) == "pillar_0", "子节点命名 pillar_0 正确")

	print("[gen-hotload] v2 模式B：并存式——新 GDScript 对象，新旧实例共存…")
	var gd2 := GDScript.new()
	gd2.source_code = _make_code(5)
	_check(gd2.reload() == OK, "v2 源码 reload() 返回 OK")
	var inst2 = gd2.new()
	inst2.build_scene()
	_check(inst2.get_child_count() == 5, "新实例按 v2 构建出 5 个（实际 %d）" % inst2.get_child_count())
	_check(inst1.get_child_count() == 3, "旧实例不受影响，仍为 3 个（实际 %d）" % inst1.get_child_count())

	print("[gen-hotload] v3 模式A：替换式——先释放实例，再 reload 同一脚本…")
	inst1.free()
	gd1.source_code = _make_code(7)
	_check(gd1.reload() == OK, "释放实例后 reload() 返回 OK")
	var inst3 = gd1.new()
	inst3.build_scene()
	_check(inst3.get_child_count() == 7, "v3 构建出 7 个对象（实际 %d）" % inst3.get_child_count())

	inst2.free()
	inst3.free()
	if fail_count == 0:
		print("[gen-hotload] PASS：GDScript 运行时生成 + 两种热载模式全部通过")
	else:
		print("[gen-hotload] FAIL: %d 处断言失败" % fail_count)
	quit(1 if fail_count > 0 else 0)


## 模拟 LLM 生成的场景构建代码（真实接入后由服务端模型输出，此处为模板模拟）
func _make_code(count: int) -> String:
	var offset := (count - 1) * 0.75
	return """extends Node3D
## AI 生成的场景构建代码（运行时热载，非磁盘资源）

func build_scene() -> void:
	for i in %d:
		var mi := MeshInstance3D.new()
		mi.name = "pillar_" + str(i)
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.4
		mesh.bottom_radius = 0.4
		mesh.height = 3.0
		mi.mesh = mesh
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.4, 0.3, 0.2)
		mi.material_override = mat
		mi.position = Vector3(i * 1.5 - %.2f, 1.5, 0)
		add_child(mi)
""" % [count, offset]


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  ✓ " + msg)
	else:
		fail_count += 1
		print("  ✗ FAIL " + msg)
