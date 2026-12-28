// Project the estimated relief into the printed insert. The outer margin
// is pinned to the sleeve to prevent gaps when nearer surfaces move.
struct InsertPoint {float4 position [[position]];float2 uv;float light;};
float insertDepth(texture2d<float> map,float2 uv){
    constexpr sampler s(address::clamp_to_edge,filter::linear);
    return map.sample(s,uv,level(0.)).r;
}
vertex InsertPoint insertVertex(uint v [[vertex_id]],constant float4 &params [[buffer(0)]],
                                texture2d<float> map [[texture(0)]]){
    uint k=v%6,cell=v/6;
    float2 corner=float2(k==1||k==2||k==4,k==2||k==4||k==5);
    float2 uv=(float2(cell%160,cell/160)+corner)/160.;
    float2 stepUV=float2(.006,0.);
    float l=insertDepth(map,uv-stepUV),r=insertDepth(map,uv+stepUV);
    float top=insertDepth(map,uv-stepUV.yx),bottom=insertDepth(map,uv+stepUV.yx);
    float d=.5*insertDepth(map,uv)+.125*(l+r+top+bottom);
    float2 p=uv*2.-1.;
    float t=params.x, beat=params.z;
    float gain=params.y*(1.-smoothstep(.72,.995,max(abs(p.x),abs(p.y))));
    // Project the beat along the viewing axis, not the orbit direction.
    // The foreground pops forward, the far plane recedes slightly, and
    // the bevel and outer edge of the paper never move.
    float nearWeight=smoothstep(.23,.94,d);
    float push=gain*beat*mix(-.038,.27,nearWeight);
    float relief=gain*(d-.42)*.19;
    float z=relief+push;
    float2 eye=float2(.34*sin(t*1.12)+.18*sin(params.w),.21*sin(t*.87));
    float w=1.-relief*.25-push*.39;
    float2 projected=p+relief*eye+push*float2(.032,-.055);
    float3 n=normalize(float3((l-r)*3.,(top-bottom)*3.,1.));
    float3 light=normalize(float3(cos(.89*t),sin(.89*t),1.35));
    float shade=1.+gain*(.18*(dot(n,light)-light.z)+beat*.062*nearWeight);
    return InsertPoint{float4(projected*float2(1.,-1.),(.5-z)*w,w),uv,shade};
}
fragment float4 insertSurface(InsertPoint v [[stage_in]],texture2d<float> cover [[texture(0)]]){
    constexpr sampler s(address::clamp_to_edge,filter::linear,mip_filter::linear);
    return float4(cover.sample(s,v.uv).rgb*v.light,1.);
}
