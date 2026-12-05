"""code_safety 校验器单元测试（G2.4）。运行：cd server && python test_code_safety.py"""
from code_safety import validate_generated_code

GOOD = """extends Node3D
## AI 生成：工坊场景

func build_scene() -> void:
	var ground := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(6, 0.2, 6)
	ground.mesh = gm
	ground.position = Vector3(0, -0.1, 0)
	add_child(ground)
"""

BAD_CASES = [
    ("文件IO", GOOD + "\nvar f := FileAccess.open(\"x\")"),
    ("load再入", "extends Node3D\nfunc build_scene() -> void:\n\tvar s = load(\"res://x.gd\")"),
    ("OS", "extends Node3D\nfunc build_scene() -> void:\n\tOS.execute(\"cmd\")"),
    ("缺 build_scene", "extends Node3D\nfunc hello() -> void:\n\tpass"),
    ("错 extends", "extends Node\nfunc build_scene() -> void:\n\tpass"),
    ("get_tree", GOOD + "\n\tget_tree().quit()"),
    ("JSON", GOOD + "\n\tvar j := JSON.new()"),
    ("超长", "extends Node3D\nfunc build_scene() -> void:\n\tpass\n" + "\t#\n" * 200),
    ("空", ""),
    ("PackedScene", GOOD + "\n\tvar p := PackedScene.new()"),
    ("下划线内部名", GOOD + "\n\tvar __x := 1"),
]

fail = 0
ok = validate_generated_code(GOOD)
if not ok["ok"]:
    print("✗ FAIL 合法代码被拒:", ok["reason"]); fail += 1
else:
    print("✓ 合法场景代码通过")

for name, code in BAD_CASES:
    r = validate_generated_code(code)
    if r["ok"]:
        print(f"✗ FAIL {name} 未被拦截"); fail += 1
    else:
        print(f"✓ {name} 拦截: {r['reason']}")

print("[code-safety] " + ("PASS" if fail == 0 else f"FAIL {fail}"))
raise SystemExit(1 if fail else 0)
