//!HOOK MAIN
//!BIND HOOKED
//!DESC GemiNeko Highlight Clamp
vec4 hook() {
    vec4 c = HOOKED_tex(HOOKED_pos);
    vec3 l = HOOKED_texOff(vec2(-1.0, 0.0)).rgb;
    vec3 r = HOOKED_texOff(vec2( 1.0, 0.0)).rgb;
    vec3 u = HOOKED_texOff(vec2(0.0, -1.0)).rgb;
    vec3 d = HOOKED_texOff(vec2(0.0,  1.0)).rgb;
    vec3 peak = max(max(l,r), max(u,d));
    vec3 over = max(c.rgb - peak - vec3(0.012), vec3(0.0));
    // 保护孤立的强反差高光，只压低小幅过冲。
    vec3 weight = vec3(1.0) - smoothstep(vec3(0.04), vec3(0.18), over);
    return vec4(c.rgb - 0.72 * weight * over, c.a);
}
