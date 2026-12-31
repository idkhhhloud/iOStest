#include <metal_stdlib>
using namespace metal;
struct Vertex { float4 position [[position]]; float2 uv; };
vertex Vertex screenVertex(uint i [[vertex_id]]) {
    float2 uv = float2((i << 1) & 2, i & 2);
    return {float4(uv * 2.0 - 1.0, 0, 1), uv};
}
fragment float4 rampFragment(Vertex v [[stage_in]], constant float& headroom [[buffer(0)]]) {
    float l = v.uv.y > 0.24 ? v.uv.x * headroom : v.uv.x;
    return float4(float3(l), 1);
}
fragment float4 loadFragment(Vertex v [[stage_in]], constant float& time [[buffer(0)]]) {
    float2 p = v.uv * 2.0 - 1.0;
    float a = 0;
    for (int i=1; i<=32; ++i) {
        p = sin(p.yx * 1.81 + time * 0.2 + float(i) * 0.05 + v.uv);
        a += length(p) * 0.04;
    }
    return float4(0.45 + 0.42 * cos(a * 5 + float3(1.4, 0.4, 0.0)), 1);
}
