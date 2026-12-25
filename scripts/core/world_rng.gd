class_name WorldRng
extends RefCounted

## 确定性哈希随机：相同输入永远得到相同输出。
## 用于无限城市的程序化生成，保证区块卸载后重新加载结果一致。

const MASK := 2147483647


static func _mix(n: int) -> int:
	var x := n & MASK
	x = (x ^ (x >> 15)) * 2246822519 & MASK
	x = (x ^ (x >> 13)) * 3266489917 & MASK
	x = x ^ (x >> 16)
	return x & MASK


static func h(x: int, y: int, s: int) -> int:
	var n := (x * 374761393 + y * 668265263 + s * 1442695043) & MASK
	return _mix(n)


## 返回 [0,1) 之间的确定性浮点数
static func f(x: int, y: int, s: int) -> float:
	return float(h(x, y, s) % 1000000) / 1000000.0


## 返回 [lo,hi] 之间的确定性整数
static func ri(x: int, y: int, s: int, lo: int, hi: int) -> int:
	if hi <= lo:
		return lo
	return lo + int(h(x, y, s) % (hi - lo + 1))


## 返回 [a,b) 之间的确定性浮点数
static func fr(x: int, y: int, s: int, a: float, b: float) -> float:
	return a + (b - a) * f(x, y, s)
