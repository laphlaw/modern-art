// CD label viewed from above. The print rotates under a stationary softbox.
fragment float4 discPlayer(float4 position [[position]],constant float *u [[buffer(0)]],
                          texture2d<float> cover [[texture(0)]],texture2d<float> label [[texture(1)]]){
    constexpr sampler s(address::clamp_to_edge,filter::linear,mip_filter::linear);
    float2 size=float2(u[0],u[1]);
    float radius=.418*min(size.x,size.y);
    float2 p=(position.xy-.5*size)/radius;
    float r=length(p), px=1./radius;
    float2 q=rotate2(p,-u[12]);
    float theta=atan2(p.y,p.x);
    float3 glow=cover.sample(s,.5+.26*p,level(6.)).rgb;
    float3 bg=.012+.19*glow*exp(-.78*r*r);
    bg*=.24+.76*smoothstep(.95,1.19,length(p-float2(.018,.065)));
    float3 silver=float3(.82,.89,.98);
    float3 spectrum=.54+.46*cos(float3(0.,2.1,4.2)+13.*theta+3.*r);
    float band=pow(abs(cos(theta+.78)),16.);
    float gleam=pow(abs(cos(theta+.39)),90.);
    float3 foil=silver*(.36+.18*sin(theta*4.)+.48*band+.31*gleam)+spectrum*band*.48;
    float3 fallback=foil;
    if(u[5]<.5) fallback=mix(foil,cover.sample(s,.5+.49*q).rgb,.74);
    float3 ink=label.sample(s,.5+.483*q).rgb;
    float3 c=mix(fallback,ink,u[10]);
    float stripe=exp(-pow(abs(p.x+.57*p.y+.54)*6.,2.));
    c=c*(.975+.025*cos(theta-.7))+.047*stripe*silver+.024*band*spectrum;
    // Clear polycarbonate rim, mirror band and standard 15 mm spindle hole.
    c=mix(c,foil,smoothstep(.983,.986,r));
    c=mix(c,.16*silver,.78*smoothstep(.993,.996,r));
    c+=silver*.59*exp(-abs(r-.998)*570.);
    c=mix(c,foil*.76,1.-smoothstep(.217,.222,r));
    float3 hub=bg*.54+foil*.36+.044*sin(r*670.);
    c=mix(c,hub,1.-smoothstep(.186,.19,r));
    c+=silver*(.43*exp(-abs(r-.189)*500.)+.58*exp(-abs(r-.128)*590.)+.28*exp(-abs(r-.217)*580.));
    float mask=smoothstep(.125-px,.125+px,r)*(1.-smoothstep(1.-px,1.+px,r));
    return float4(mix(bg,c,mask),1.);
}
