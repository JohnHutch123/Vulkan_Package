#version 450
// One eye's image bent to look straight through a headset viewer's lens
// (Vulkan_StereoComposite).  The maths is TvgViewerProfile.WindowToImage's.
layout(set = 0, binding = 0) uniform sampler2DArray eyes;
layout(push_constant) uniform Lens {
    vec4 map;        // window pixel -> screen tangent: scale x, y, offset x, y
    vec4 tangents;   // what the eye's image covers: left, right, top, bottom
    vec4 bend;       // k1, k2, red scale, blue scale
    int  layer;
} lens;
layout(location = 0) out vec4 outColor;

// Where a view tangent is in the image; outside it is black.
float fetch(vec2 t, int channel)
{
    vec2 uv = vec2((t.x + lens.tangents.x) / (lens.tangents.x + lens.tangents.y),
                   (t.y + lens.tangents.z) / (lens.tangents.z + lens.tangents.w));
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0))))
        return 0.0;
    return textureLod(eyes, vec3(uv, float(lens.layer)), 0.0)[channel];
}

void main()
{
    vec2  t  = gl_FragCoord.xy * lens.map.xy + lens.map.zw;
    float r2 = dot(t, t);
    vec2  q  = t * (1.0 + r2 * (lens.bend.x + r2 * lens.bend.y));
    outColor = vec4(fetch(q * lens.bend.z, 0), fetch(q, 1), fetch(q * lens.bend.w, 2), 1.0);
}
