class_name DigitalHumanExpression
## 数字人表情预设（M1-G 数字人验证）：情绪 → ARKit 52 blendshape 权重
##
## 运行时通用模块（零景点内容）。真实设备上由 XRFaceTracker（OpenXR）实时驱动，
## 本机无头显时由 npc.reply 的 emotion 字段触发预设（mock 路径）。
## 命名归一：Godot XRFaceTracker 与 MetaHuman OpenRigLogic 均对齐 ARKit 52 标准；
## RPM 旧资产用 _L/_R 后缀，加载时归一为 ARKit 名（Left/Right）。

const ARKIT_ORDER := [
	"eyeBlinkLeft", "eyeLookDownLeft", "eyeLookInLeft", "eyeLookOutLeft", "eyeLookUpLeft",
	"eyeSquintLeft", "eyeWideLeft", "eyeBlinkRight", "eyeLookDownRight", "eyeLookInRight",
	"eyeLookOutRight", "eyeLookUpRight", "eyeSquintRight", "eyeWideRight", "browDownLeft",
	"browInnerUp", "browOuterUpLeft", "browDownRight", "browOuterUpRight", "cheekPuff",
	"cheekSquintLeft", "cheekSquintRight", "jawClose", "jawForward", "jawLeft", "jawOpen",
	"jawRight", "mouthClose", "mouthDimpleLeft", "mouthDimpleRight", "mouthFrownLeft",
	"mouthFrownRight", "mouthFunnel", "mouthLeft", "mouthLowerDownLeft", "mouthLowerDownRight",
	"mouthPressLeft", "mouthPressRight", "mouthPucker", "mouthRight", "mouthRollLower",
	"mouthRollUpper", "mouthShrugLower", "mouthShrugUpper", "mouthSmileLeft", "mouthSmileRight",
	"mouthStretchLeft", "mouthStretchRight", "mouthUpperUpLeft", "mouthUpperUpRight",
	"noseSneerLeft", "noseSneerRight"]


## RPM 旧命名 → ARKit 标准名
static func normalize_name(raw: String) -> String:
	if raw.ends_with("_L"):
		return raw.trim_suffix("_L") + "Left"
	if raw.ends_with("_R"):
		return raw.trim_suffix("_R") + "Right"
	return raw


## 情绪 → {ARKit名: 权重}（与 server pipeline 的 emotion 词表对齐：neutral/excited/sad）
static func preset(emotion: String) -> Dictionary:
	match emotion:
		"excited":
			return {
				"mouthSmileLeft": 0.8, "mouthSmileRight": 0.8,
				"cheekSquintLeft": 0.5, "cheekSquintRight": 0.5,
				"eyeSquintLeft": 0.35, "eyeSquintRight": 0.35,
				"eyeWideLeft": 0.3, "eyeWideRight": 0.3,
				"browInnerUp": 0.3, "browOuterUpLeft": 0.25, "browOuterUpRight": 0.25,
			}
		"sad":
			return {
				"mouthFrownLeft": 0.65, "mouthFrownRight": 0.65,
				"browDownLeft": 0.5, "browDownRight": 0.5,
				"browInnerUp": 0.35,
				"eyeSquintLeft": 0.25, "eyeSquintRight": 0.25,
			}
		"surprise":
			return {
				"eyeWideLeft": 0.9, "eyeWideRight": 0.9,
				"browOuterUpLeft": 0.8, "browOuterUpRight": 0.8,
				"browInnerUp": 0.5, "jawOpen": 0.5,
			}
		_:  # neutral
			return {}
