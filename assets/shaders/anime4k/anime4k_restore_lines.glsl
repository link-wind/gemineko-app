//!HOOK MAIN
//!BIND HOOKED
//!DESC GemiNeko Directional Line Restore
vec4 hook() {
    vec4 c = HOOKED_tex(HOOKED_pos);
    vec3 l = HOOKED_texOff(vec2(-1.0, 0.0)).rgb;
    vec3 r = HOOKED_texOff(vec2( 1.0, 0.0)).rgb;
    vec3 u = HOOKED_texOff(vec2(0.0, -1.0)).rgb;
    vec3 d = HOOKED_texOff(vec2(0.0,  1.0)).rgb;
    vec3 lum = vec3(0.2126, 0.7152, 0.0722);
    float dx = dot(abs(c.rgb-l) + abs(c.rgb-r), lum);
    float dy = dot(abs(c.rgb-u) + abs(c.rgb-d), lum);
    vec3 along = 0.5 * mix(l+r, u+d, smoothstep(-0.04, 0.04, dx-dy));
    float flatWeight = 1.0 - smoothstep(0.02, 0.12, min(dx,dy));
    float ink = max(dot(0.25*(l+r+u+d)-c.rgb, lum), 0.0);
    vec3 color = mix(c.rgb, along, 0.32*flatWeight) - vec3(min(0.022, 0.12*ink));
    return vec4(max(color, vec3(0.0)), c.a);
}
