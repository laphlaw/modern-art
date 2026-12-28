// Spinning CD uses the same view, depth and fracture coordinates as Slow Glass.
fragment float4 discPlayer(float4 pos [[position]],constant float *u [[buffer(0)]],
                          texture2d<float> cover [[texture(0)]]){
    float2 size=float2(u[0],u[1]);
    float2 p=(pos.xy-.5*size)/(.418*min(size.x,size.y));
    constexpr sampler haze(address::clamp_to_edge,filter::linear,mip_filter::linear);
    float3 glow=u[5]>.5 ? float3(.19,.21,.24) : cover.sample(haze,.5+.26*p,level(6.)).rgb;
    return float4(.012+.19*glow*exp(-.78*dot(p,p)),1.);
}

struct DiscPoint {float4 position [[position]]; float2 pane; float side;};
vertex DiscPoint discVertex(uint v [[vertex_id]],constant float *u [[buffer(0)]]){
    uint k=v%6,face=v/1536;
    float a=float((v/6)%256+uint(k==1||k==2||k==4))*6.2831853/256.;
    bool outer=k==2||k==4||k==5;
    float radius=face<2 ? (outer ? 1.:.125) : (face==2 ? 1.:.125);
    float z=.0045-((face<2 ? face==1 : outer) ? u[35]:0.);
    float2 p=radius*float2(cos(a),sin(a));
    float3 moving=float3(rotate2(p,u[40]),z);
    float pivot=.5*u[35]-.0045;
    moving.xz=rotate2(moving.xz+float2(0,pivot),u[41])-float2(0,pivot);
    return DiscPoint{glassClip(glassWorld(moving,u),u),p,float(face)};
}
float3 discPrint(float2 p,bool underside,constant float *u,texture2d<float> cover,texture2d<float> label){
    constexpr sampler s(address::clamp_to_edge,filter::linear,mip_filter::linear);
    float r=length(p);
    float2 q=rotate2(float2(u[39]>0. ? -p.x:p.x,p.y),-u[12]);
    float2 litPoint=rotate2(p,u[40]);
    float theta=atan2(litPoint.y,litPoint.x)+(u[37]+u[41])*.67;
    float3 bg=float3(.034,.037,.043);
    float3 silver=float3(.82,.89,.98);
    float3 spectrum=.54+.46*cos(float3(0.,2.1,4.2)+13.*theta+3.*r);
    float band=pow(abs(cos(theta+.78)),16.);
    float gleam=pow(abs(cos(theta+.39)),90.);
    float3 foil=silver*(.36+.18*sin(theta*4.)+.48*band+.31*gleam)+spectrum*band*.48;
    float3 fallback=foil;
    if(u[5]<.5) fallback=mix(foil,cover.sample(s,.5+.49*q).rgb,.74);
    float3 ink=label.sample(s,.5+.483*q).rgb;
    float3 c=mix(fallback,ink,u[10]);
    if(underside){
        float spectral=pow(abs(sin(theta+.37)),12.);
        float3 prism=.5+.5*cos(float3(0.,2.1,4.2)+theta*17.-r*2.);
        c=foil*.78+spectral*prism*.86+.04*sin(870.*r);
        c*=1.-.16*smoothstep(.95,.96,r);
    }
    float stripe=exp(-pow(abs(litPoint.x+.57*litPoint.y+.54)*6.,2.));
    c=c*(.975+.025*cos(theta-.7))+.047*stripe*silver+.024*band*spectrum;
    // Clear polycarbonate rim, mirror band and standard 15 mm spindle hole.
    c=mix(c,foil,smoothstep(.983,.986,r));
    c=mix(c,.16*silver,.78*smoothstep(.993,.996,r));
    c+=silver*.59*exp(-abs(r-.998)*570.);
    c=mix(c,foil*.76,1.-smoothstep(.217,.222,r));
    float3 hub=bg*.54+foil*.36+.044*sin(r*670.);
    c=mix(c,hub,1.-smoothstep(.186,.19,r));
    c+=silver*(.43*exp(-abs(r-.189)*500.)+.58*exp(-abs(r-.128)*590.)+.28*exp(-abs(r-.217)*580.));
    return c;
}
fragment float4 discSurface(DiscPoint g [[stage_in]],constant float *u [[buffer(0)]],
                           texture2d<float> cover [[texture(0)]],texture2d<float> label [[texture(1)]]){
    float3 color=discPrint(g.pane,(u[39]>0.)!=(g.side==1.),u,cover,label);
    if(g.side>1.5)color=float3(.46,.53,.59)*(.83+.44*sin(11.*g.pane.y));
    return float4(color*bulletShadow(rotate2(g.pane,u[40]),u),1.);
}
fragment float4 discFragments(GlassPoint g [[stage_in]],constant float *u [[buffer(0)]],
                             texture2d<float> cover [[texture(0)]],texture2d<float> label [[texture(1)]]){
    float2 pane=g.uv*2.-1.;
    float r=length(pane);
    if(r>1. || r<.125)discard_fragment();
    float3 n=normalize(g.normal),view=normalize(g.view);
    float3 env=studio(reflect(-view,n),cover,u[5]);
    float3 face=discPrint(pane,(u[39]>0.)!=(g.layer<.5),u,cover,label);
    float edge=smoothstep(.001,.32,g.edge);
    float fresnel=pow(1.-saturate(abs(dot(view,n))),3.);
    float3 lit=mix(face,env,.08+.54*fresnel);
    float3 c=mix(face,lit,smoothstep(.0,.18,g.progress));
    c=mix(c,.21*face+.69*env+float3(.12,.15,.18),edge*g.crack);
    return float4(c*bulletShadow(rotate2(pane,u[40]),u),1.);
}
