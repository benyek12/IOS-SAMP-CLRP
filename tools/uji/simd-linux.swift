// Pengganti kecil modul `simd` milik Apple, hanya untuk menjalankan tes pembaca kota di Linux.
// Rumusnya mengikuti dokumentasi Apple; aplikasi di iPhone tetap memakai simd asli.
import Foundation

struct simd_float3x3 {
    var columns: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)
    init(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) { columns = (a, b, c) }
    static func * (m: simd_float3x3, v: SIMD3<Float>) -> SIMD3<Float> { m.columns.0 * v.x + m.columns.1 * v.y + m.columns.2 * v.z }
    static func * (a: simd_float3x3, b: simd_float3x3) -> simd_float3x3 { simd_float3x3(a * b.columns.0, a * b.columns.1, a * b.columns.2) }
}

struct simd_float4x4 {
    var columns: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
    init(columns: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)) { self.columns = columns }
    init(_ q: simd_quatf) {
        let x = q.act(SIMD3(1, 0, 0)), y = q.act(SIMD3(0, 1, 0)), z = q.act(SIMD3(0, 0, 1))
        columns = (SIMD4(x, 0), SIMD4(y, 0), SIMD4(z, 0), SIMD4(0, 0, 0, 1))
    }
    static func * (m: simd_float4x4, v: SIMD4<Float>) -> SIMD4<Float> {
        m.columns.0 * v.x + m.columns.1 * v.y + m.columns.2 * v.z + m.columns.3 * v.w
    }
    static func * (a: simd_float4x4, b: simd_float4x4) -> simd_float4x4 {
        simd_float4x4(columns: (a * b.columns.0, a * b.columns.1, a * b.columns.2, a * b.columns.3))
    }
    /// Cukup untuk matriks tulang: rotasi + geser.
    var inverse: simd_float4x4 {
        let a = columns.0, b = columns.1, c = columns.2, t = columns.3
        let p = SIMD3(t.x, t.y, t.z)
        let ax = SIMD3(a.x, a.y, a.z), bx = SIMD3(b.x, b.y, b.z), cx = SIMD3(c.x, c.y, c.z)
        return simd_float4x4(columns: (SIMD4(a.x, b.x, c.x, 0), SIMD4(a.y, b.y, c.y, 0), SIMD4(a.z, b.z, c.z, 0),
                                       SIMD4(-simd_dot(ax, p), -simd_dot(bx, p), -simd_dot(cx, p), 1)))
    }
}

let matrix_identity_float3x3 = simd_float3x3(SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1))
let matrix_identity_float4x4 = simd_float4x4(columns: (SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0, 0, 1)))

struct simd_quatf {
    var vector: SIMD4<Float>
    init(vector: SIMD4<Float>) { self.vector = vector }
    init(ix: Float, iy: Float, iz: Float, r: Float) { vector = SIMD4(ix, iy, iz, r) }
    init(_ m: simd_float3x3) {
        let a = m.columns.0, b = m.columns.1, c = m.columns.2
        let t = a.x + b.y + c.z
        if t > 0 {
            let s = (t + 1).squareRoot() * 2
            vector = SIMD4((b.z - c.y) / s, (c.x - a.z) / s, (a.y - b.x) / s, s / 4)
        } else if a.x > b.y && a.x > c.z {
            let s = (1 + a.x - b.y - c.z).squareRoot() * 2
            vector = SIMD4(s / 4, (b.x + a.y) / s, (c.x + a.z) / s, (b.z - c.y) / s)
        } else if b.y > c.z {
            let s = (1 + b.y - a.x - c.z).squareRoot() * 2
            vector = SIMD4((b.x + a.y) / s, s / 4, (c.y + b.z) / s, (c.x - a.z) / s)
        } else {
            let s = (1 + c.z - a.x - b.y).squareRoot() * 2
            vector = SIMD4((c.x + a.z) / s, (c.y + b.z) / s, s / 4, (a.y - b.x) / s)
        }
    }
    func act(_ v: SIMD3<Float>) -> SIMD3<Float> {
        let u = SIMD3(vector.x, vector.y, vector.z)
        let t = simd_cross(u, v) * 2
        return v + t * vector.w + simd_cross(u, t)
    }
}

func simd_dot(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { (a * b).sum() }
func simd_dot(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { (a * b).sum() }
func simd_dot(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> Float { (a * b).sum() }
func simd_length(_ a: SIMD3<Float>) -> Float { simd_dot(a, a).squareRoot() }
func simd_length(_ a: SIMD4<Float>) -> Float { simd_dot(a, a).squareRoot() }
func simd_distance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { simd_length(a - b) }
func simd_normalize(_ a: SIMD3<Float>) -> SIMD3<Float> { a / simd_length(a) }
func simd_normalize(_ a: simd_quatf) -> simd_quatf { simd_quatf(vector: a.vector / simd_length(a.vector)) }
func simd_cross(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
    SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
}
func simd_min(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> { SIMD3(min(a.x, b.x), min(a.y, b.y), min(a.z, b.z)) }
func simd_max(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> { SIMD3(max(a.x, b.x), max(a.y, b.y), max(a.z, b.z)) }
func simd_slerp(_ a: simd_quatf, _ b: simd_quatf, _ t: Float) -> simd_quatf {
    var e = b.vector
    var c = simd_dot(a.vector, e)
    if c < 0 { e = -e; c = -c }
    if c > 0.9995 { return simd_normalize(simd_quatf(vector: a.vector + (e - a.vector) * t)) }
    let w = acos(c)
    return simd_quatf(vector: a.vector * (sin((1 - t) * w) / sin(w)) + e * (sin(t * w) / sin(w)))
}
