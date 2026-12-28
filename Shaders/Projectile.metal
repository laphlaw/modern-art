// Anchor the shared projectile lens to the projected strike point on
// either object, independent of the perspective used for the rotating shell.
float4 projectileClip(float3 pos,float3 strike,constant float *u){
    float3 center=glassWorld(strike,u);
    float dist=lensZ-pos.z;
    // Compress depth beyond the strike so receding shots clear the frame.
    float ratio=dist/(lensZ-center.z);
    float w=glassClip(center,u).w*(ratio>1. ? 1.+.25*(1.-exp(-4.*(ratio-1.))) : ratio);
    float2 scale=float2(2.,-2.)*min(u[0],u[1])/float2(u[0],u[1]);
    return float4(pos.xy*scale*glassScale(u[37]),w*(1.-.11/max(.01,dist)),w);
}
float2 projectileScreen(float3 local,float3 strike,constant float *u){
    float4 clip=projectileClip(glassWorld(local,u),strike,u);
    return clip.xy/max(.001,clip.w)*float2(.5,-.5)*float2(u[0],u[1])/min(u[0],u[1]);
}
// A train of expanding air vortices. Work in the plane of the projected
// shot so every ring follows the same diagonal as the randomized strike.
float3 wake(texture2d<float> src,float3 color,float2 uv,float2 size,float time,float projectile,float impact,float2 strike,uint seed,constant float *u){
    float3 v=float3(u[31],u[32],u[33])/impact;
    float3 origin=float3(strike,.0045);
    float3 base=origin-normalize(v)*.24;
    float3 tail=base+v*(projectile-impact);
    float2 end=projectileScreen(origin,origin,u);
    float2 rear=projectileScreen(tail,origin,u);
    float2 axis=normalize(end-projectileScreen(base,origin,u)+float2(.000001,0));
    float2 normal=float2(-axis.y,axis.x);
    float2 point=(uv-.5)*size/min(size.x,size.y);
    float x=dot(end-point,axis), y=dot(point-end,normal);
    float start=max(0.,dot(end-rear,axis));
    if(x<start || abs(y)>.23)return color;
    float t=max(0.,time-impact);
    float back=x-start;
    float fade=smoothstep(0.,.018,back)*(1.-smoothstep(.39,1.52,t));
    float age=back+.24*t;
    // Keep the turbulence anchored to the shot, even on rewind.
    float phase=chipRand(seed)*6.2831853;
    float curl=sin(19.*x-3.*t+phase)+.52*sin(37.*x+4.*t-phase);
    y+=.022*t*t+(.002+.021*age)*curl;
    float width=.008+.049*age;
    float2 q=float2(13.*x-t*.81,29.*y+t*1.1)+phase*6.;
    float gust=vaporNoise(q*.72)-.5;
    float fog=.55*vaporNoise(q+gust*1.5)+.30*vaporNoise(q*2.3)+.15*vaporNoise(q*5.);
    float d=y/width+gust*1.55;
    float wisp=exp(-d*d*1.9)*(.3+.7*fog)+.41*exp(-d*d*.39)*fog;
    wisp+=.33*exp(-pow(abs(d-.82*curl)*3.,2.));
    float spacing=.084;
    float wave=(x+.045*t)/spacing;
    float2 bend=0.;
    float sheen=0.,vapor=0.;
    for(int k=-2;k<=2;k++){
        float i=floor(wave+.5)+k;
        if(i<1.)continue;
        uint key=seed+uint(i)*23;
        float a=chipRand(key),b=chipRand(key+1),c=chipRand(key+2);
        float center=(i+.62*(a-.5))*spacing-(.035+.02*c)*t;
        if(center<start+.014)continue;
        float radius=(.028+.061*center+.021*t)*(.68+.68*b);
        float2 p=float2(x-center,y)/radius;
        p.y+=.40*(c-.5)+.10*sin(phase+i+t*2.);
        p.x=(p.x+(.62*(a-.5)+.1*sin(i+2.*t))*p.y)/(.38+.30*c);
        float r=length(p);
        if(r>1.9)continue;
        float2 slope=p/max(.001,r);
        float2 flow=slope*(1.3+.65*b)+float2(i*3.2+phase,t*.83);
        float eddy=vaporNoise(flow+.52*gust);
        float edge=r-1.+.33*(eddy-.5)+.18*gust;
        float band=exp(-edge*edge*(16.+29.*a));
        float arc=smoothstep(.23,.68,eddy+.56*(fog-.5));
        float power=smoothstep(.014,.075,center-start)*exp(-center*.82)*(.47+.68*chipRand(key+3));
        bend+=power*band*(normal*slope.y-axis*slope.x)*(.003+.009*arc);
        float spec=pow(abs(dot(slope,rotate2(float2(.56,-.8285),c-.5))),4.);
        sheen+=power*arc*exp(-edge*edge*125.)*(.06+.53*spec);
        vapor+=power*band*(.13+.68*fog)*arc;
    }
    float2 offset=bend*fade*min(size.x,size.y)/size;
    float3 background=src.sample(linearClamp,uv+offset).rgb;
    background.b=src.sample(linearClamp,uv+offset*1.19).b;
    float3 mist=mix(float3(.32,.46,.49),float3(.84,.96,.99),fog);
    float density=wisp*.76*exp(-age*1.3)+vapor*.85;
    return mix(background,mist,saturate(density*fade))+float3(.64,.93,1.)*sheen*fade;
}
// Turn a copper jacket profile around the flight axis. The tip intersects
// the Blender impact origin at the impact time supplied by the animation clock.
struct Projectile {
    float4 position [[position]];
    float3 normal,view;
    float station;
};
// The projectile and its wake share the same contact plane and lens.
float3 projectileOrigin(constant float *u){
    return float3(strikePoint(u),.0045-u[35]*(u[43]>0. ? .5 : u[30]));
}
vertex Projectile bulletVertex(uint index [[vertex_id]], constant float *u [[buffer(0)]]) {
    const float2 profile[17]={
        float2(0,0),float2(.002,.009),float2(.007,.016),float2(.016,.024),
        float2(.030,.033),float2(.047,.040),float2(.069,.046),float2(.092,.049),
        float2(.12,.05),float2(.181,.05),float2(.184,.047),float2(.194,.047),
        float2(.197,.05),float2(.22,.05),float2(.237,.044),float2(.24,.041),float2(.24,0)};
    uint seg=index/6/48, col=(index/6)%48, k=index%6;
    uint row=seg+uint(k==1||k==2||k==4);
    float a=6.2831853*(float(col)+float(k==2||k==4||k==5))/48.;
    float2 point=profile[row];
    float2 tangent=normalize(profile[seg+1]-profile[seg]);
    if(row>0 && row<9)tangent=normalize(profile[row+1]-profile[row-1]);
    float3 velocity=float3(u[31],u[32],u[33])/u[24];
    float3 axis=normalize(velocity),right=normalize(cross(axis,float3(0,1,0)));
    float3 radial=cos(a)*right+sin(a)*cross(axis,right);
    float3 strike=projectileOrigin(u);
    float3 tip=strike+velocity*(u[29]-u[24]);
    float3 pos=glassWorld(tip-axis*point.x+radial*point.y,u);
    float camera=lensZ;
    Projectile o;
    o.position=projectileClip(pos,strike,u);
    o.view=float3(0.,0.,camera)-pos;
    o.normal=radial*tangent.x+axis*tangent.y;
    o.normal.xz=rotate2(o.normal.xz,u[37]);
    o.station=point.x;
    return o;
}
fragment float4 bulletSurface(Projectile g [[stage_in]],constant float *u [[buffer(0)]],
    texture2d<float> tex [[texture(0)]]){
    float3 n=normalize(g.normal),v=normalize(g.view),r=reflect(-v,n);
    float3 copper=float3(.98,.49,.19);
    float3 env=studio(r,tex,u[5]);
    float strip=exp(-pow(abs(r.y+.52*r.x+.39)*6.,2.));
    float3 body=copper*(.15+.5*saturate(-n.y)+.64*strip)+env*float3(.92,.60,.31);
    body+=float3(1.,.86,.65)*pow(saturate(dot(r,normalize(float3(-.1,-.83,.6)))),18.);
    if(g.station>.182 && g.station<.196)body*=.51;
    if(g.station>.239)body*=.6;
    // Keep a warm rim against the dark opening behind the artwork.
    body+=float3(.62,.26,.07)*pow(1.-abs(dot(n,v)),2.);
    if(u[38]>0.)body+=float3(.16,.074,.024);
    return float4(body,1.);
}


// Share the bullet's perspective and depth test on both sides of the disc.
// Each group of 84 billboards spans one launch-vector length.
struct RearVapor {
    float4 position [[position]];
    float2 local;
    float age,alpha,seed,ring;
};
vertex RearVapor rearVaporVertex(uint index [[vertex_id]],constant float *u [[buffer(0)]]){
    uint i=index/6,k=index%6;
    uint key=uint(u[28])+i*13;
    float a=chipRand(key),b=chipRand(key+1),c=chipRand(key+2);
    float3 flight=float3(u[31],u[32],u[33]);
    float3 base=projectileOrigin(u);
    // Sample along the flight axis, not the local depth of a tilted disc.
    // Emit only after the back of the jacket passes each sample.
    float travel=length(flight);
    bool rear=u[30]>0.;
    float station=(float(i)+.62*a)/84.;
    // A rear pass is visible before contact too. Include the jacket and
    // a short wake at launch, then let the disc depth mask hide the middle.
    bool rearPass=rear && u[43]>0.;
    float start=rearPass ? -1.25 : (rear ? .02 : -1.);
    float z=(start+station*(rear && !rearPass ? .98 : 1.))*travel;
    float passed=(z+.24)*u[24]/travel;
    float now=u[29]-u[24];
    float age=(now-passed)/12.5;
    if(u[43]==0.){
        float rate=rear ? 4.3 : 2.1;
        age+=(max(0.,now)-max(0.,passed))*(1./rate-1./12.5);
    }
    float t=max(0.,age);
    float3 center=glassWorld(base+flight*(z/travel),u);
    float phase=chipRand(uint(u[28]))*6.283185;
    float2 curl=float2(sin(z*9.+phase+t*4.),cos(z*7.+phase-t*3.));
    center.xy+=(.012+.055*t)*curl+.031*(float2(a,c)-.5);
    center.y-=.083*t*t;
    bool ring=i%7==2;
    float radius=(ring ? .123+.052*c : .067+.041*b)+t*.117;
    float2 corner=float2(k==1||k==2||k==4 ? 1.:-1.,k==2||k==4||k==5 ? 1.:-1.);
    float2 offset=rotate2(corner*float2(1.,.74+.32*a),b*6.28+t*(c-.5)*2.5);
    float dist=lensZ-center.z;
    RearVapor o;
    o.position=projectileClip(center+float3(offset*radius,0.),base,u);
    o.local=corner;o.seed=a*59.;o.age=t;o.ring=ring?1.:0.;
    o.alpha=smoothstep(0.,u[43]>0. ? .010 : .025,age)*(1.-smoothstep(.18,1.02,t))*smoothstep(.22,.68,dist);
    if(!rear || (rearPass && z<0.)) o.alpha*=1.45;
    if(o.alpha<.001) o.position=float4(2.,2.,2.,1.);
    return o;
}
fragment float4 rearVaporSurface(RearVapor g [[stage_in]]){
    if(g.alpha<.001)discard_fragment();
    float2 p=g.local;
    float2 flow=p*2.6+g.seed+float2(-.65,1.21)*g.age;
    float roll=vaporNoise(flow*.7)-.5;
    float2 q=flow+roll*1.25;
    float fog=.56*vaporNoise(q)+.29*vaporNoise(2.2*q)+.15*vaporNoise(5.*q);
    float r=length(p)+.26*roll;
    float edge=r-.62-.15*(fog-.5);
    float arc=exp(-edge*edge*96.)*smoothstep(.22,.69,fog)*.74;
    float cloud=(1.-smoothstep(.04,.91,r))*smoothstep(.16,.79,fog)*.34;
    float3 mist=mix(float3(.27,.42,.47),float3(.86,.97,1.),fog);
    return float4(mist,g.alpha*mix(cloud,arc,g.ring)*(1.-smoothstep(.83,1.,length(p))));
}
