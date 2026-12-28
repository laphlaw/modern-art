// Project the front lid back to case coordinates so the hot edge stays
// attached to the turning plastic. Positive y points down.
// The preview loops. A timed track traverses the melt once, skipping
// restoration. Turbulence and ash physics still use elapsed seconds.
constant float finalBurnStage=29.4;
// Both materials follow one burn front, with a short lag for the foil.
float lidFront(float x,float phase){
    float spread=sin(3.14159265*phase);
    return 1.-2.31*phase + spread*(.21*abs(x+.48)-.22);
}
constant float burnRate=.5;
constant float burnCycle=36./burnRate;
// The insert sits 10 mm above the pavement. World y points toward the viewer.
constant float streetAngle=-.245, streetPitch=.72, streetDistance=3.9;

float3 streetView(float3 p){
    p.xy=rotate2(p.xy,streetAngle);
    p.yz=rotate2(p.yz,streetPitch);
    return p;
}
float2 streetPlane(float2 ray,float height){
    float cs=cos(streetPitch),sn=sin(streetPitch);
    float d=(streetDistance*cs-height)/max(.12,cs+ray.y*sn);
    return rotate2(float2(ray.x*d,(ray.y*d+height*sn)/cs),-streetAngle);
}
float fireField(float2 p){
    return .56*vaporNoise(p)+.27*vaporNoise(p*2.13+7.4)+.12*vaporNoise(p*4.31)+.05*vaporNoise(p*9.3);
}
// Use the wood ash photograph at two scales. Low-frequency
// relief follows the larger fragments; full resolution retains the fine flakes.
constexpr sampler ashSampler(address::mirrored_repeat,filter::linear,mip_filter::linear);
float2 ashUV(float2 p){return .5+rotate2(p,.47)*float2(.74,1.11);}
float ashHeight(texture2d<float> photo,float2 p,float stage){
    float front=lidFront(p.x,saturate(stage/finalBurnStage));
    float lumps=vaporNoise(rotate2(p,.64)*3.2+17.);
    float relief=photo.sample(ashSampler,ashUV(p),level(2.)).g;
    float2 rim=float2(1.07,.92)-abs(p);
    float margin=min(min(rim.x,rim.y),p.y-front);
    float mound=smoothstep(-.10,.34,margin+.30*(lumps-.5)+.13*(relief-.5));
    float center=1.-smoothstep(.13,1.24,length(p*float2(.89,1.)));
    return mound*(.013+.048*center+.036*lumps+.021*relief);
}
float3 ashBed(texture2d<float> photo,float3 groundColor,float2 ground,float2 ray,float stage,float restore,float t){
    if(stage<.15 || restore>=1. || any(abs(ground)>float2(1.68,1.95))) return groundColor;
    float2 base=ground+float2(.035,.018);
    float2 slope=streetPlane(ray,.92)-ground;
    float2 p=base;
    float height=0.;
    // Walk down the camera ray to the first visible surface, then refine it.
    float bottom=0.,top=.12;
    for(int j=1;j<=6;j++){
        float z=.12-float(j)*.02;
        if(ashHeight(photo,base+slope*z,stage)>z){bottom=z;top=z+.02;break;}
        top=z;
    }
    if(top>.001){
        for(int j=0;j<4;j++){
            float mid=(bottom+top)*.5;
            if(ashHeight(photo,base+slope*mid,stage)>mid)bottom=mid;
            else top=mid;
        }
        height=(bottom+top)*.5;
        p+=slope*height;
    }
    float2 sun=float2(-.79,-.61);
    float cast=ashHeight(photo,base+sun*.115,stage);
    groundColor*=1.-.64*smoothstep(.012,.14,cast)*(1.-restore);
    float2 bounds=abs(p)-float2(caseWidth,1.);
    float consumed=p.y-lidFront(p.x,saturate(stage/finalBurnStage));
    float3 flakes=photo.sample(ashSampler,ashUV(p),level(1.7)).rgb;
    float3 dust=photo.sample(ashSampler,.31+rotate2(p,-.64)*float2(1.38,2.07),level(2.6)).rgb;
    flakes=mix(flakes,dust,.18+.46*fireField(p*4.));
    float grainSize=fireField(rotate2(p,.62)*9.);
    float border=max(bounds.x,bounds.y)+.10+.53*(grainSize-.5)+.24*(.58-flakes.g);
    float coverage=smoothstep(.0,.13,consumed+.07*(grainSize-.5))*(1.-restore);
    float core=1.-smoothstep(-.13,.065,border);
    float scatter=smoothstep(.52,.72,flakes.g)*(1.-smoothstep(.03,.22,border));
    float pockets=fireField(rotate2(p,.32)*3.7);
    float deposit=smoothstep(.23,.57,.55*pockets+.28*grainSize+.17*flakes.g);
    float bed=max(core,scatter*.50)*coverage*(.26+.72*deposit);
    if(bed<.001) return groundColor;
    float2 dx=float2(.022,0.);
    float2 grad=float2(ashHeight(photo,p+dx,stage)-ashHeight(photo,p-dx,stage),
                       ashHeight(photo,p+dx.yx,stage)-ashHeight(photo,p-dx.yx,stage));
    float3 n=normalize(float3(-grad,.052));
    float light=saturate(dot(n,float3(sun*.76,.65)));
    float occlusion=saturate((ashHeight(photo,p+sun*.085,stage)-height-.014)*7.);
    float shade=(.55+.46*light)*(1.-.46*occlusion);
    float3 ash=mix(flakes,float3(flakes.g),.42)*shade;
    ash*=.69+.24*smoothstep(.0,.075,height);
    float warmth=exp(-max(consumed,0.)*5.)*light;
    ash+=float3(.43,.11,.02)*warmth*(.8+.2*sin(4.*t+grainSize*8.));
    return mix(groundColor,ash,bed);
}

// A 120 mm disc with a 15 mm spindle hole and 1.2 mm thick polycarbonate.
// Intersect both faces in case space, retaining the visible inner and outer walls.
float discFront(float x,float phase,float t){
    float bend=.14*sin(5.*x+1.4)+.063*sin(16.*x+t*.73)+.042*sin(34.*x-t);
    float gap=.28*smoothstep(.01,.16,phase)*(1.-smoothstep(.83,1.,phase));
    return lidFront(x+.088,phase)+gap+.35*bend;
}
// Trapped gas blisters in the laminate. The base stays fixed in disc
// coordinates, with pinprick highlights and amber rims on the raised caps.
float3 blisterLayer(float3 substrate,float2 p,float density,float warmth,float pixel){
    float2 cell=floor(p);
    float2 rnd=fract(sin(float2(dot(cell,float2(41.7,81.3)),dot(cell,float2(29.3,17.9))))*9271.37);
    float2 v=fract(p)-.5-.46*(rnd-.5);
    float radius=.085+.32*min(rnd.y,1.65-1.04*rnd.y);
    float2 u=rotate2(v,.38*(rnd.x-.5))*float2(1.,.8+.4*rnd.x)/radius;
    float dist=length(u);
    float aa=clamp(pixel/radius,.065,.62);
    float coverage=(1.-smoothstep(1.-aa,1.+aa,dist))*smoothstep(.03,.36,density-.53*rnd.x);
    float3 normal=normalize(float3(u,sqrt(saturate(1.-dist*dist))+.035));
    float sun=pow(saturate(dot(normal,normalize(float3(-.36,-.45,.82)))),16.);
    float band=pow(saturate(dot(normal,normalize(float3(.42,.71,.43)))),6.);
    float3 cap=substrate*(.27+.58*normal.z)+float3(.29,.21,.107)*band;
    cap+=float3(1.,.93,.73)*sun*(.43+.68*rnd.x+warmth);
    cap+=float3(.115,.083,.056)*smoothstep(.62,.9,dist);
    return mix(substrate,cap,coverage);
}
// Sample the same advancing heat front in world space for the raised
// surface, inner and outer walls and the footprint on the pavement.
float plasticSet(float2 p,float phase){
    float behind=p.y-lidFront(p.x+.088,phase)-.20;
    return smoothstep(-.09,.28,behind)*smoothstep(0.,.12,phase);
}
float2 discMaterial(float2 p,float phase){
    float set=plasticSet(p,phase);
    float a=atan2(p.y,p.x);
    float outer=smoothstep(.35,.95,length(p));
    float scallop=.068+.087*sin(3.*a+.8)+.054*sin(7.*a-.52)+.033*cos(13.*a+1.1)+.016*sin(23.*a);
    float2 lip=p*scallop+.031*float2(sin(9.*p.y),cos(7.*p.x));
    float2 hub=float2(.043+.22*p.x+.024*sin(14.*p.y),-.033-.17*p.y+.018*sin(16.*p.x));
    return p+set*mix(hub,lip,outer);
}
float gasDome(float2 p,float2 center,float2 axes){
    float2 u=(p-center)/axes;
    float v=saturate(1.-dot(u,u));
    return v*v;
}
float discLift(float2 p,float phase,float t){
    float set=plasticSet(p,phase);
    float a=atan2(p.y,p.x);
    float curl=smoothstep(.52,.99,length(p))*pow(.5+.5*sin(5.*a+.8*sin(9.*a)),2.);
    float blisters=.135*gasDome(p,float2(.44,.43),float2(.24,.19))
        +.099*gasDome(p,float2(-.44,.59),float2(.18,.24))
        +.16*gasDome(p,float2(-.56,-.22),float2(.25,.20))
        +.13*gasDome(p,float2(.28,-.59),float2(.31,.20))
        +.08*gasDome(p,float2(.69,-.1),float2(.14,.20))
        +.085*gasDome(p,float2(-.11,.37),float2(.14,.12));
    float swell=1.+(1.-set)*(.64+.31*sin(t*3.2+11.*p.x));
    float folds=.023*sin(9.*p.x+4.*p.y)+.018*cos(14.*p.y+sin(12.*p.x));
    return set*(.024+folds+.175*curl+blisters*swell);
}
float3 compactDisc(float3 bg,float2 ray,float phase,float t,float caseEdge,float restore,float bass){
    float2 center=float2(.088,0.);
    float2 base=streetPlane(ray,-.027)-center;
    float2 slopeRay=streetPlane(ray,.973)-center-base;
    float lift=0.;
    // Find the first point where the camera ray meets the buckled sheet.
    if(length(base)<1.65 && phase>.001){
        float lo=-.025,hi=.32;
        for(int i=1;i<=12;i++){
            float z=.32-float(i)*.029;
            if(z<=discLift(base+z*slopeRay,phase,t)){lo=z;break;}
            hi=z;
        }
        for(int i=0;i<5;i++){
            float z=(lo+hi)*.5;
            if(z<=discLift(base+z*slopeRay,phase,t))lo=z;
            else hi=z;
        }
        lift=(hi+lo)*.5;
    }
    float2 world=base+slopeRay*lift;
    float2 q=discMaterial(world,phase);
    float2 bottom=discMaterial(world-.0192*slopeRay,phase);
    float edge=discFront(world.x,phase,t);
    float d=edge-world.y;
    float ignite=smoothstep(.0,.07,phase)*(1.-smoothstep(.91,1.,phase));
    float rough=fireField(float2(q.x*26.,t*.63));
    float heat=ignite*exp(-abs(d)*6.);
    d+=heat*.115*(rough-.5);
    // Deform the silhouette, spindle hole and printed rings together.
    float r=length(q),rb=length(bottom);
    float aa=max(.001,fwidth(r));
    float face=smoothstep(.12-aa,.12+aa,r)*(1.-smoothstep(.96-aa,.96+aa,r));
    float back=smoothstep(.12-aa,.12+aa,rb)*(1.-smoothstep(.96-aa,.96+aa,rb));
    float wall=max(0.,back-face);
    float charred=1.-smoothstep(-.055,.065,d);
    float shadow=length(discMaterial(streetPlane(ray,-.08)-center-float2(.027,.04)-lift*float2(.35,.46),phase));
    bg*=1.-.65*smoothstep(.08,.16,shadow)*(1.-smoothstep(.95,1.06,shadow))*(1.-restore);
    float angle=atan2(q.y,q.x);
    float spin=.08*sin(.31*t)+.16*heat;
    float a=angle+spin+heat*.37*(rough-.5);
    // Radial diffraction fans and reflected strips of sky.
    float fan=sin(a*2.+.16*r+.3);
    float3 rainbow=.5+.5*cos(float3(0.,2.09,4.18)+fan*10.+r*1.5);
    float band=exp(-fan*fan*12.);
    float sheen=pow(abs(cos(a+.91)),14.)+.26*pow(abs(cos(a-.61)),24.);
    float3 silver=float3(.52,.56,.62)*(.85+.28*sin(a*2.+.57)+.14*sin(a*6.));
    silver*=float3(.36,.43,.56);
    silver+=float3(.34,.37,.42)*sheen+band*(rainbow-.15)*.84;
    silver+=.018*sin(785.*r)+.015*cos(205.*r);
    float3 hub=bg*.48+float3(.13,.145,.16)+.3*sheen;
    float data=smoothstep(.335,.342,r)*(1.-smoothstep(.919,.93,r));
    float3 metalColor=mix(hub,silver,data);
    metalColor+=float3(.6,.62,.67)*(.75*exp(-abs(r-.124)*240.)+.42*exp(-abs(r-.259)*160.)+
        .63*exp(-abs(r-.316)*190.)+.45*exp(-abs(r-.938)*210.)+.84*exp(-abs(r-.955)*310.));
    metalColor*=1.-.55*exp(-abs(r-.30)*105.);
    float bounce=exp(-abs(q.y-caseEdge)*4.)*smoothstep(-1.35,-.98,caseEdge);
    metalColor+=float3(1.,.33,.058)*(.36*heat+.49*bounce)*(.56+.36*sheen+.3*rough);
    metalColor*=1.-.89*ignite*(1.-smoothstep(.0,.14,d+.08*(rough-.5)));

    // The laminate beads up into a thick tarry meniscus and thin strands.
    // Each bead samples its own root so the drop stays round on a steep lip.
    float chord=length(discMaterial(float2(world.x,edge),phase));
    float fuel=ignite*(1.-smoothstep(.92,1.015,chord));
    float2 flow=float2(q.x*6.,q.y*3.4+t*1.7);
    flow.x+=2.2*(fireField(flow*.73)-.5);
    float tongues=fireField(flow);
    float patch=fireField(float2(q.x*4.3,t*.62));
    float fire=smoothstep(.45,.735,tongues+.63*(patch-.5)+.055*bass-1.37*max(d,0.));
    // Pin cooled blisters to the disc instead of sliding them with the flame.
    float2 pores=q*float2(18.,21.)+.13*heat*float2(sin(t),cos(t));
    float2 cell=floor(pores);
    float2 local=fract(pores)-.5;
    float seed=grain(cell);
    float radius=.09+.28*seed+.055*heat*sin(2.4*t+seed*22.);
    float bubble=length(local-.17*float2(sin(seed*17.),cos(seed*38.)))/radius;
    float blister=max(0.,1.-bubble*bubble);
    float gel=fireField(q*11.+.19*heat*float2(sin(t),cos(t)));
    float width=.081+.072*gel;
    float lip=width-abs(d-.038+.048*(gel-.5));
    float strand=-1.;
    for(int j=0;j<2;j++){
        float spacing=j==0 ? .31:.217;
        float id=floor(world.x/spacing);
        float rand=grain(float2(id+41.,j+3.));
        float root=spacing*(id+.24+.52*rand);
        float rootY=discFront(root,phase,t);
        float age=fract(t*(.12+.11*rand)+rand*8.42);
        float stretch=(.075+.24*rand)*smoothstep(.04,.94,age)*(j==0 ? 1.:.59);
        float wet=1.-smoothstep(.89,1.,age);
        float dy=world.y-rootY;
        float dx=world.x-root-.014*sin(13.*dy+t*.81+rand*9.);
        float neck=(.014+.019*rand+.026*exp(-max(0.,dy)*18.))*wet;
        float stem=neck-length(float2(dx,dy-clamp(dy,0.,stretch)));
        float bead=(.022+.025*rand)*wet-length(float2(dx,.84*(dy-stretch)));
        float drop=max(stem,bead);
        drop-=smoothstep(.89,.96,length(float2(root,rootY)));
        strand=max(strand,drop);
    }
    float goo=max(lip,strand);
    float mask=smoothstep(-.006,.005,goo)*ignite;
    float dome=sqrt(saturate(lip/width))*.057+sqrt(saturate(strand/.036))*.034;
    float folds=fireField(q*float2(5.,8.)+.78*gel);
    float height=dome*ignite+.026*folds+.012*gel+.006*blister+.00065*vaporNoise(q*73.);
    float2 slope=float2(dfdx(height),dfdy(height))/max(.0001,float2(length(dfdx(q)),length(dfdy(q))));
    float3 n=normalize(float3(-slope,1.));
    float3 reflection=reflect(normalize(float3(.05,.43,-1.)),n);
    float gloss=pow(saturate(dot(reflection,normalize(float3(-.37,-.44,.83)))),26.);
    float streak=exp(-abs(reflection.x+.37*reflection.y-.31)*19.)*smoothstep(-.3,.35,reflection.z);
    float amber=pow(saturate(.34+.63*gel+.31*n.y+.19*patch),3.);
    float3 resin=float3(.018,.012,.017)+float3(.48,.19,.047)*amber*(.37+.84*patch);
    resin+=float3(.78,.88,1.)*(1.4*gloss+.73*streak+.13*pow(1.-n.z,3.));
    resin+=float3(1.,.43,.11)*(.16+.78*fire)*pow(saturate(-reflection.y),5.);
    resin+=float3(.49,.36,.25)*exp(-abs(bubble-.86)*11.)*saturate(-local.y*6.)*smoothstep(.01,.05,lip);
    // The advancing melt leaves an opaque, puckered black lacquer. Preserve
    // the raised hub and rim highlights even when the foil is fully charred.
    float rings=exp(-abs(r-.124)*235.)+.46*exp(-abs(r-.259)*154.)
        +.7*exp(-abs(r-.316)*170.)+.52*exp(-abs(r-.938)*180.)+exp(-abs(r-.955)*240.);
    // Heat buckles the recording layer in patches. Let iridescent film
    // show through between the raised, blistered areas of dark polymer.
    float2 uv=rotate2(q,.48);
    float2 warped=uv+.095*float2(sin(5.*uv.y+2.*uv.x),sin(6.*uv.x-3.*uv.y));
    float pool=fireField(warped*3.1+8.);
    float flowLine=warped.y+.21*sin(4.*warped.x)+.16*(pool-.5);
    float fold=sin(flowLine*12.+2.*pool);
    float damage=.82*pool+.24*gel+.083*fold+.056;
    float crust=smoothstep(.39,.59,damage);
    float ridge=exp(-abs(damage-.48)*33.);
    float fanAngle=angle+.55*fold+.28*(pool-.5);
    float3 film=.5+.5*cos(float3(.1,2.2,4.3)+5.*sin(fanAngle*2.)+r*2.1);
    float3 foil=float3(.235,.228,.213)+.155*film+.105*fold;
    float spec=pow(saturate(cos(2.*fanAngle+.3)),13.);
    foil+=float3(.91,.96,1.)*(.5*spec+.26*ridge);
    float3 lacquer=mix(foil,float3(.037,.016,.011)+float3(.205,.134,.065)*pow(saturate(.24+.56*fold+.46*gel),2.),crust);
    lacquer+=float3(.93,.74,.45)*ridge*(.11+.72*pow(saturate(.47+.53*fold),3.));
    float density=smoothstep(.43,.72,damage)*smoothstep(.28,.58,gel+.16*pool);
    float2 field=uv+.021*float2(sin(18.*uv.y+5.*uv.x),cos(21.*uv.x-4.*uv.y))+.037*float2(gel,folds);
    float pixel=max(length(dfdx(q)),length(dfdy(q)));
    lacquer=blisterLayer(lacquer,rotate2(field,.87)*41.,density,heat,pixel*41.);
    lacquer=blisterLayer(lacquer,field*10.+.37,density*(.86+.32*fold),heat,pixel*10.);
    float hubMask=1.-smoothstep(.295,.337,r);
    float3 smokedHub=float3(.23,.25,.29)+.29*sheen+.07*film;
    lacquer=mix(lacquer,smokedHub,hubMask*.86);
    float rimLight=.5+.5*cos(2.*angle-.8);
    lacquer+=float3(.72,.77,.85)*rings*(.37+.55*rimLight);
    lacquer+=float3(.96,.27,.038)*heat*(.22+.64*gel);
    // Shade the larger buckles independently of the gas bubbles on the foil.
    float2 e=float2(.008,0.);
    float2 gradient=float2(discLift(world+e,phase,t)-discLift(world-e,phase,t),
                           discLift(world+e.yx,phase,t)-discLift(world-e.yx,phase,t))/.016;
    float3 bent=normalize(float3(-gradient,1.));
    float3 reflected=reflect(normalize(float3(.13,-.69,-.76)),bent);
    float keyLight=saturate(dot(bent,normalize(float3(-.55,-.65,.72))));
    float shine=pow(saturate(dot(reflected,normalize(float3(-.4,-.24,.91)))),17.);
    float rimShine=exp(-abs(reflected.y-.28)*14.)*smoothstep(.15,.75,reflected.z);
    lacquer*=.35+.85*keyLight;
    lacquer+=float3(.88,.90,1.)*(.85*shine+.39*rimShine);
    float3 surface=mix(metalColor,lacquer,charred);
    surface=mix(surface,resin,mask);
    float3 rim=mix(float3(.155,.18,.23)+.23*sheen,float3(.023,.017,.026)+.15*rimLight,charred);
    float3 c=mix(bg,rim,wall*(1.-restore));
    c=mix(c,surface,face*(1.-restore));
    // Small flames flare intermittently, leaving the wet surface visible.
    float flare=fire*fuel*smoothstep(-.05,.035,d)*smoothstep(.055,.15,chord);
    c+=fuel*float3(.14,.046,.012)*exp(-abs(d)*9.)*(.24+patch);
    c=mix(c,float3(1.76,.46,.05)+float3(.3,.53,.43)*smoothstep(.48,.84,tongues),flare);
    return c;
}

float3 burnCase(texture2d<float> src,depth2d<float> depth,texture2d<float> road,texture2d<float> photo,float2 uv,float2 size,float time,float bass,float duration,float streetLens,float shift){
    float2 streetOffset=float2(shift,-.052);
    constexpr sampler s(address::clamp_to_edge,filter::linear);
    bool synced=duration>0.;
    float t=synced ? time:fmod(time,burnCycle);
    float fraction=synced ? saturate(t/duration):0.;
    float stage=synced ? fraction*finalBurnStage:t*burnRate;
    float phase=saturate(stage/finalBurnStage);
    float finish=smoothstep(.91,1.,phase);
    float scale=min(size.x,size.y);
    float2 ray=((uv-.5)*size/scale-streetOffset)/streetLens;
    float2 p=streetPlane(ray,.08);
    float2 ground=streetPlane(ray,-.08);
    float x=p.x,y=p.y;
    constexpr sampler pavement(address::repeat,filter::linear,mip_filter::linear);
    float2 asphaltUV=.5+rotate2(ground,.47)*.115;
    float3 stone=road.sample(pavement,asphaltUV).rgb;
    float vignette=1.-.57*smoothstep(.17,.95,length((uv-.5)*size/scale));
    float3 bg=stone*float3(.78,.85,.96)*vignette;
    float fade=smoothstep(0.,1.6,stage)*(1.-smoothstep(32.,35.8,stage));
    float reach=abs(x+.48);
    float heat=smoothstep(-.08,.2,stage*.19-reach);

    float active=heat*fade*(1.-finish);
    float waves=fireField(float2(x*3.7,t*.17));
    float rough=fireField(float2(x*22.,t*.36));
    // Viscous filaments stretch under gravity and pinch off at varied times.
    float strand=x*8.5+.19*sin(x*14.+t*.47);
    float id=floor(strand);
    float age=fract(t*.245+grain(float2(id,3.)));
    float dx=abs(fract(strand)-.5);
    float drop=exp(-dx*dx*(32.+82.*age))*age*age*(1.-smoothstep(.84,1.,age));
    float sag=.095*(waves-.45)+.04*(rough-.5)+.32*drop+.09*sin(6.*x+t*.4);
    float edge=lidFront(x,phase)+active*sag;
    float h=edge-y;
    float side=caseWidth-abs(x);
    float fuel=active*smoothstep(-.035,.045,side)*smoothstep(-1.22,-.94,edge);
    float2 flow=float2(x*6.,y*3.1+t*2.05);
    float turbulence=fireField(flow*.84+float2(0,t*.51))-.5;
    flow.x+=turbulence*2.7+.44*sin(y*8.+t*2.4+x*3.);
    float plume=fireField(flow+float2(.6*turbulence,-turbulence));
    float flicker=.78+.27*sin(t*7.+x*5.)+.2*bass;
    float soft=active*exp(-abs(h)*4.6);
    float2 sampleP=p;
    sampleP.y-=soft*(.11+.3*drop+.09*waves);
    sampleP.x+=soft*(.06*(rough-.5)+.017*sin(31.*y+5.*x+t));
    // Refract the lid through rising hot air. Broad eddies carry faster
    // ribbons upward, fading with distance from the source.
    float lift=edge-y-active*sag;
    float shimmer=active*smoothstep(-.16,.04,side)*smoothstep(-1.22,-.94,edge)
        *smoothstep(-.035,.21,lift)*(1.-smoothstep(.26,1.16,lift));
    if(shimmer>.001){
        float2 air=float2(x*10.,y*5.5+t*3.9);
        air.x+=2.5*turbulence+.56*sin(y*9.+t*4.+x*4.);
        float eddy=fireField(air)-.5;
        float ribbon=vaporNoise(air*float2(2.7,2.1)+float2(eddy*3.,t*2.))-.5;
        float ripple=vaporNoise(air.yx*1.8+eddy)-.5;
        sampleP+=shimmer*(.8+.46*plume+.18*bass)*float2(.11*eddy+.039*ribbon,.058*ripple);
    }
    float3 warped=streetView(float3(sampleP,.08));
    float2 lookup=.5+(streetOffset+warped.xy*streetLens/(streetDistance-warped.z))*scale/size;
    float3 lid=src.sample(s,lookup).rgb;
    float occupied=depth.read(uint2(clamp(lookup*size,float2(0.),size-1.)))<.9999 ? 1.:0.;
    float soot=active*(1.-smoothstep(.02,.24,h+.09*(plume-.5)));
    lid*=1.-.93*soot;
    float restore=synced ? 0.:smoothstep(31.,35.8,stage);
    float cut=(1.-restore)*mix(heat*smoothstep(-.001,.005,-h+.009*(rough-.5)),1.,finish);
    // Contact occlusion and the longer, softer shadow cast by the lid.
    float front=mix(min(1.,edge-active*sag),1.,restore);
    float2 footprint=abs(ground)-float2(caseWidth,1.);
    float gap=max(max(footprint.x,footprint.y),ground.y-front);
    float2 cast=ground-float2(.065,.055);
    float shadow=max(max(abs(cast.x)-caseWidth,abs(cast.y)-1.),cast.y-front);
    float remains=smoothstep(-1.12,-.98,front);
    bg*=1.-remains*(.52*(1.-smoothstep(-.02,.13,shadow))+.39*exp(-max(gap,0.)*37.));
    float residue=fireField(ground*9.);
    float stain=1.-smoothstep(-.08,.17,max(footprint.x,footprint.y)+.24*(residue-.5));
    bg*=1.-stain*smoothstep(.0,.25,ground.y-front)*(.21+.48*residue)*(1.-restore)*heat;
    bg=ashBed(photo,bg,ground,ray,stage,restore,t);
    float spill=length(float2(max(0.,abs(ground.x)-caseWidth),ground.y-edge+active*sag));
    bg+=stone*float3(2.7,.66,.075)*active*flicker*exp(-spill*3.6)*smoothstep(-1.3,-.93,edge);
    bg=compactDisc(bg,ray,phase,t,edge,restore,bass);
    float3 c=mix(bg,lid,occupied*(1.-cut));
    float hot=fuel*(.52+.8*rough);
    c+=hot*float3(1.,.21,.018)*1.65*exp(-abs(h)*65.);
    float rimDistance=abs(h-active*sag);
    c+=fuel*float3(.86,.12,.015)*exp(-rimDistance*7.)*flicker;
    // Advected smoke, incandescent cores and thin translucent flame tips.
    float height=max(0.,h);
    float smoke=fuel*smoothstep(.12,.48,h)*exp(-height*1.65)*smoothstep(.32,.77,plume);
    c=mix(c,float3(.28,.235,.23),smoke*.62);
    float fire=(plume-.32)*1.75+.45*turbulence+.11*flicker-height*(1.32-.38*waves);
    float intensity=fuel*smoothstep(-.075,.014,h)*smoothstep(.0,.46,fire);
    float3 flame=float3(1.6,.22,.018)+float3(.5,.74,.12)*smoothstep(.18,.62,fire)
                 +float3(.4,.36,.61)*smoothstep(.54,.95,fire);
    c=c*(1.-intensity*.77)+flame*intensity;
    return c;
}
