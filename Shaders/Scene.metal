#include <metal_stdlib>
using namespace metal;
vertex float4 plane(uint i [[vertex_id]]) {
    return float4(i==1 ? 3. : -1., i==2 ? 3. : -1.,0,1);
}
float2 rotate2(float2 v,float a){
    return v*cos(a)+float2(-v.y,v.x)*sin(a);
}
float grain(float2 p){
    return fract(52.982*fract(dot(p,float2(.06711056,.00583715))));
}
float3 dusk(float2 uv){
    float2 p=uv-.5;
    float3 sky=mix(float3(.10,.045,.28),float3(1.,.30,.17),smoothstep(-.55,.14,p.y));
    float r=length(p+float2(0,.085));
    sky+=float3(.45,.21,.02)*exp(-7.*r);
    if(r<.205) sky=mix(float3(1.,.97,.70),float3(1.,.45,.16),smoothstep(-.26,.15,p.y));
    for(int i=0;i<6;i++){
        float x=p.x*9.+float(i)*23.;
        float hill=.04+.069*i+.049*sin(x)+.018*sin(x*2.7)+.006*sin(x*8.)-.26*abs(p.x);
        if(p.y>hill) sky=mix(float3(.78,.18,.31),float3(.045,.023,.14),float(i)*.195);
    }
    return sky+.075*(grain(floor(uv*850.))-.5);
}
float3 art(texture2d<float> tex,float2 uv,float demo,float lod){
    constexpr sampler s(address::mirrored_repeat,filter::linear,mip_filter::linear);
    if(demo>0.) return dusk(1.-abs(fract(uv*.5)*2.-1.));
    return tex.sample(s,uv,level(lod)).rgb;
}
constexpr sampler linearClamp(address::clamp_to_edge,filter::linear);
float radiusBox(float2 p) {return max(abs(p.x),abs(p.y));}
float3 journey(texture2d<float> tex,texture2d<float> nearMap,texture2d<float> farMap,float2 p,float ready,float demo){
    float d=radiusBox(p);
    float3 c=art(tex,.5+p/.49,demo,0.);
    if(ready>0.){
        float3 outer=farMap.sample(linearClamp,.5+p).rgb;
        float3 middle=nearMap.sample(linearClamp,.5+p/.7).rgb;
        c=mix(c,middle,smoothstep(.222,.244,d));
        c=mix(c,outer,smoothstep(.32,.349,d));
    }
    return c;
}
float3 illuminate(texture2d<float> tex,float2 uv,float3 c,float t,float high,float demo){
    float3 glow=art(tex,uv,demo,3.);
    float warm=smoothstep(.38,.85,glow.r)*smoothstep(.03,.34,glow.r-glow.b);
    float light=smoothstep(.65,1.,dot(c,float3(.25,.62,.13)));
    float fire=.55+.26*sin(31.*t+uv.x*42.)+.19*sin(51.*t+uv.y*73.);
    return c+(warm*glow*float3(1.,.63,.29)+light*c*.4)*fire*(.16+high*1.9);
}
// Project the jacket onto the artwork from a soft upper-left key light.
// Each cross section has its own distance to the glass and penumbra.
float bulletShadow(float2 point,constant float *u){
    float dt=u[29]-u[24];
    if(u[30]>0.)return 1.;
    if(u[4]!=4. || dt < -2.95 || dt > .65) return 1.;
    float2 strike=float2(u[26],u[27]);
    float3 velocity=float3(u[31],u[32],u[33])/u[24];
    float3 tip=float3(strike,0.)+velocity*dt;
    float3 axis=normalize(velocity);
    float2 lightSlope=float2(.29,.66);
    float2 relative=point-tip.xy-tip.z*lightSlope;
    if(dot(relative,relative)>.34) return 1.;
    float shade=0.;
    for(int i=0;i<10;i++){
        float station=.012+.022*i;
        float height=tip.z-axis.z*station;
        float radius=.019+.031*smoothstep(.0,.082,station);
        float penumbra=.007+.175*max(0.,height);
        float2 offset=relative+station*(axis.xy+axis.z*lightSlope);
        float dist=length(offset*float2(1.,.87));
        float coverage=1.-smoothstep(radius-penumbra,radius+penumbra,dist);
        shade=max(shade,coverage*smoothstep(-.024,.015,height)*exp(-2.1*max(0.,height)));
    }
    return 1.-.78*shade;
}
// Jewel case in pane coordinates. The paper insert stays square.
constant float caseWidth=1.138;
float3 jewel(texture2d<float> tex,float2 pane,float demo){
    float2 q=pane;
    float2 inset=(q-float2(.099,0.))/.967;
    float3 paper=art(tex,.5+.5*inset,demo,0.);
    float2 wall=float2(caseWidth,1.)-abs(q);
    float border=min(wall.x,wall.y);
    float skylight=.5+.5*cos(q.y*12.+q.x*3.);
    float3 clear=float3(.76,.875,.94);
    float3 color=paper;
    float edge=1.-radiusBox(inset);
    float gloss=q.x+.51*q.y;
    float soft=.08*exp(-pow(abs(gloss+.68)*4.,2.))+.035*smoothstep(.48,.5,gloss);
    color=color*(1.-.26*exp(-max(0.,edge)*95.))+clear*soft;
    if(edge<0.){
        float track=min(wall.y,caseWidth-q.x);
        float line=.17+.14*skylight+.29*cos(track*445.);
        color=clear*max(.065,line)+.11*paper;
        if(q.x<-.868){
            float rib=.5+.5*cos((q.x+caseWidth)*318.);
            float sheen=.52+.48*cos(8.*q.y);
            color=float3(.034,.041,.054)+clear*(.025+.19*pow(rib,3.)*(.48+.52*sheen));
            color+=clear*.17*exp(-abs(q.x+.886)*170.);
        }
    }
    // Molded retaining tabs.
    float2 tabs=abs(float2(abs(q.x-.099)-.73,abs(q.y)-.975))-float2(.085,.029);
    float tab=max(tabs.x,tabs.y);
    if(tab<0.)color=mix(color,clear,.17);
    color+=clear*.37*exp(-abs(tab)*480.);
    if(border<.019)color=clear*(.16+.27*skylight+.19*cos(border*460.));
    color+=clear*(.34*exp(-abs(border-.004)*530.)+.23*exp(-abs(border-.018)*650.));
    return color;
}
fragment float4 scene(float4 pos [[position]],constant float *u [[buffer(0)]],texture2d<float> tex [[texture(0)]],
    texture2d<float> mask [[texture(1)]],texture2d<float> plate [[texture(2)]],
    texture2d<float> nearMap [[texture(3)]],texture2d<float> farMap [[texture(4)]]){
    float2 size=float2(u[0],u[1]);
    float t=u[2], b=u[3], mode=u[4], demo=u[5];
    float2 p=(pos.xy-.5*size)/min(size.x,size.y);
    float r=length(p), a=atan2(p.y,p.x);
    float2 q=rotate2(p,.09*t);
    float3 color=art(tex,.5+q*.75,demo,7.)*.42;
    if(mode==7.) return float4(float3(.014,.009,.014)*exp(-4.*r*r),1.);
    if(mode<.5){
        float phase=r-.014*sin(7.*a+t)-.022*b;
        float ring=fract(phase*13.-t*.31);
        float2 v=rotate2(q,a*-2.+floor(phase*13.-t*.31)*.32);
        float3 ink=art(tex,.5+v*(1.25+.13*ring),demo,2.);
        color+=ink*(.18+.42*pow(ring,4.)+.25*b);
        color+=float3(.9,.75,.6)*.26*smoothstep(.96,1.,ring);
    } else if(mode<1.5){
        float k=abs(fract(a*1.90986+.045*t)-.5)*.523599;
        float2 v=rotate2(float2(r,0.),k);
        color=art(tex,.5+rotate2(v*2.1,.15*t)+float2(.11*t,-b*.1),demo,0.)*.89;
    } else if(mode<2.5){
        float2 v=p+.045*sin(13.*p.yx+t)+.03*cos(9.*q+t);
        v.y-=(.02+.135*u[7])*pow(.5+.5*sin(23.*p.x+2.*sin(11.*p.x+t)),2.)*(.6+.4*sin(3.*t+p.y*4.));
        v+=normalize(p+.00001)*(.012+.04*b)*sin(31.*r-3.*t);
        color=art(tex,.5+v*.81,demo,0.);
    } else if(mode==4.){
        color=art(tex,.5+p*.62,demo,6.)*.26*exp(-2.*r);
    } else {
        bool director=mode>5.5;
        // Director weights: intro, verse, buildup, chorus, solo, breakdown, outro.
        float intro=director ? u[13]:0.,verse=director ? u[14]:0.;
        float rise=director ? u[15]:0.,burst=director ? u[16]:0.;
        float lead=director ? u[17]:0.,shards=director ? u[18]:0.,rest=director ? u[19]:0.;
        float zoom=mode==5. ? 1.:0.;
        float melt=lead*(.63+.52*u[7]);
        float2 dir=float2(sin(.62*t),cos(.43*t))*(1.-rest)*(1.-.44*verse);
        float2 xy=p/mix(.84+.032*b+.04*sin(t*.39),.81,rest+rise+burst);
        xy*=1.+intro*.13*dot(xy,dir);
        xy+=rise*.006*float2(sin(61.*t),cos(53.*t))*(1.+b);
        xy.y-=.105*melt*(.5+.5*sin(23.*xy.x+2.*sin(t+14.*xy.x)))*sin(t*2.+xy.y*3.);
        float edge=radiusBox(xy);
        float2 uv=.5+xy*mix(.945,1.,rest);
        float2 bg=uv-.016*dir;
        float3 back=art(tex,bg,demo,0.);
        float3 front;
        if(u[10]>0.){
            float original=dot(mask.sample(linearClamp,bg).rgb,float3(1.));
            front=mix(back,plate.sample(linearClamp,bg).rgb,smoothstep(.01,.55,original));
            for(int i=0;i<3;i++){
                float phaseOffset=float(i)*2.094;
                float2 drift=float2(sin(t*.83+phaseOffset),cos(t*.67+phaseOffset));
                float2 fg=uv+dir*(.013+.009*b)+drift*.009;
                fg+=.003*float2(sin(t*1.5+fg.y*12.),cos(t*2.+fg.x*15.))*(1.+u[8]);
                float alpha=smoothstep(.08,.93,mask.sample(linearClamp,fg)[i]);
                float shadow=mask.sample(linearClamp,fg-float2(.01,.015))[i];
                front=mix(front*(1.-.25*shadow),art(tex,fg,demo,0.),alpha);
            }
        } else {
            float depth=dot(back,float3(.21,.71,.08));
            front=art(tex,bg+.024*dir*depth,demo,0.);
        }
        front=illuminate(tex,uv,front,t,u[8],demo);
        color=art(tex,.5+rotate2(p,.055*sin(t*.31))*.58,demo,6.)*.46;
        if(director){
            float2 offset=lead*(.013+.018*u[8])*float2(cos(t*2.+xy.y*8.),sin(t*3.));
            if(lead>.001){
                front.r=mix(front.r,art(tex,uv+offset,demo,0.).r,lead);
                front.b=mix(front.b,art(tex,uv-offset,demo,0.).b,lead);
            }
            float3 halo=art(tex,.5+rotate2(p,.19*t),demo,5.);
            color+=halo*verse*(.45+.28*b)*exp(-5.*abs(edge-.5));
            color*=1.-.65*shards;
            front=mix(front,art(tex,uv,demo,0.),rest);
        }
        float opacity=(1.-.46*rise-.94*burst)*(1.-smoothstep(.04,.42,shards));
        color=mix(color,front,opacity*(1.-smoothstep(.497,.501,edge)));
        if(zoom>0.){
            // Fold all radii into a repeating 8:1 zoom with matching endpoints.
            float2 v=rotate2(p,.08*sin(6.283185*u[12]))/exp2(3.*fract(u[12]));
            float radius=max(radiusBox(v),.000001);
            v*=exp2(-3.*floor(log2(16.*radius)/3.));
            float3 outer=journey(tex,nearMap,farMap,v,u[11],demo);
            float3 inner=journey(tex,nearMap,farMap,v*.125,u[11],demo);
            float3 tunnel=mix(outer,inner,smoothstep(.397,.50,radiusBox(v)));
            color=mix(color,tunnel,zoom);
        }
    }
    if(mode<1.5){
        float side=(mode<.5 ? .565 : .355)*(1.+.073*b);
        float2 uv=rotate2(p,.022*sin(t*.6))/side;
        float2 edge=abs(uv)-.471;
        float d=length(max(edge,0.))+min(max(edge.x,edge.y),0.)-.029;
        color*=.95-.65*exp(-max(d,0.)*9.);
        color=mix(color,art(tex,.5+uv,demo,0.),1.-smoothstep(-.0015,.0015,d));
        color+=.24*exp(-abs(d)*370.);
    }
    color*=1.-.68*smoothstep(.29,.78,r);
    color*=1.-u[6]*.73*smoothstep(.26,.52,abs(pos.y/size.y-.5));
    return float4(color+.034*(grain(pos.xy)-.5),1.);
}

// One point per source texel in a 160 x 160 downsample of the sleeve.
struct Dust {
    float4 position [[position]];
    float size [[point_size]];
    float4 tint;
};
vertex Dust scatter(uint i [[vertex_id]],constant float *u [[buffer(0)]],texture2d<float> tex [[texture(0)]]){
    float2 uv=(float2(i%160,i/160)+.5)/160.;
    float2 p=uv-.5;
    float t=u[2],rise=u[15],burst=u[16],beat=u[3];
    float seed=grain(floor(uv*160.)),j=grain(floor(uv*160.)+17.);
    float3 c=art(tex,uv,u[5],1.);
    float depth=dot(c,float3(.21,.72,.07))-.5;
    float2 drift=float2(cos(6.283*j+t),sin(6.283*j+t));
    float2 q=p*.81;
    q+=rise*drift*(.006+.065*seed*seed+.014*beat);
    float radius=length(p);
    float spin=burst*(4.8*radius+1.3*sin(.63*t)+.34*beat+.26*j);
    float z=sin(6.28*seed+t*1.4)*.35+depth*.42;
    q=rotate2(q,spin)*(1.+burst*(.38+beat*.35+z));
    q+=burst*(.04+.16*seed*seed)*rotate2(drift,2.*radius+t);
    float minSide=min(u[0],u[1]);
    Dust out;
    out.position=float4(q*float2(2.,-2.)*minSide/float2(u[0],u[1]),0.,1.);
    out.size=max(1.,minSide*(.006+.007*seed+.004*z*burst));
    float3 hue=.56+.44*cos(float3(0.,2.,4.)+radius*14.+t*1.3);
    float3 light=c+.65*burst*hue*(.16+length(c));
    out.tint=float4(light,(rise*.58+burst*.94)*(.55+seed*.6)*(1.-.7*u[6]*smoothstep(.26,.52,abs(out.position.y)*.5)));
    return out;
}
fragment float4 spark(Dust in [[stage_in]],float2 coord [[point_coord]]){
    float r=length(coord-.5);
    return float4(in.tint.rgb,in.tint.a*(exp(-r*r*21.)+.34*exp(-r*r*6.))*(1.-smoothstep(.4,.5,r)));
}
