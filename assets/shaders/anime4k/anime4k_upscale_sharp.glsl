//!HOOK MAIN
//!BIND HOOKED
//!DESC GemiNeko Adaptive Contour Sharpen
vec4 hook() {
    vec4 c = HOOKED_tex(HOOKED_pos);
    vec3 l = HOOKED_texOff(vec2(-1.0, 0.0)).rgb;
    vec3 r = HOOKED_texOff(vec2( 1.0, 0.0)).rgb;
    vec3 u = HOOKED_texOff(vec2(0.0, -1.0)).rgb;
    vec3 d = HOOKED_texOff(vec2(0.0,  1.0)).rgb;
    vec3 hi = max(max(l,r), max(u,d));
    vec3 lo = min(min(l,r), min(u,d));
    float edge = dot(hi-lo, vec3(0.2126, 0.7152, 0.0722));
    float gain = 0.58 * smoothstep(0.012, 0.09, edge) * (1.0 - 0.8*smoothstep(0.35, 0.85, edge));
    vec3 detail = c.rgb - 0.25 * (l+r+u+d);
    return vec4(clamp(c.rgb + detail*gain, min(lo,c.rgb), max(hi,c.rgb)), c.a);
}
