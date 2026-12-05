extends SceneTree
## 探测 splat 资源：point_count + aabb（决定场景包取景参数）
## 用法：Godot --headless --path client-godot --script tests/probe_splat.gd -- res://assets/garden_courtyard/garden-7k.splat

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		print("[probe] 用法: -- <res://路径.splat>")
		quit(1)
		return
	var res: GaussianResource = load(args[0])
	if res == null:
		print("[probe] FAIL: 加载失败（先 --import？）")
		quit(1)
		return
	print("[probe] path=", args[0])
	print("[probe] point_count=", res.point_count)
	var a: AABB = res.aabb
	print("[probe] aabb.pos=", a.position)
	print("[probe] aabb.size=", a.size)
	print("[probe] aabb.center=", a.get_center())
	print("[probe] PASS")
	quit(0)
