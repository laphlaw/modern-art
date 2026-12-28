"""Run with blender --background --factory-startup --python Glass/bake.py."""
import bpy, math, random, struct
from pathlib import Path
from mathutils import Vector, Quaternion
root=Path(__file__).resolve().parent
bpy.ops.wm.read_factory_settings(use_empty=True)
scene=bpy.context.scene
scene.render.fps=60
scene.gravity=(0,.53,0)
scene.frame_end=38
bpy.context.preferences.filepaths.save_version=0
rng=random.Random(832)
rand=rng.uniform
impact=Vector((-.087,.055))
# Fan cracks reach every corner of the square. Secondary fractures end on
# neighboring radial cracks, leaving broad plates and narrow needle slivers.
rays=[]
for corner in [(-1,-1),(1,-1),(1,1),(-1,1)]:
    rays.append(Vector(corner)-impact)
for i in range(28):
    a=math.tau*(i+rand(-.49,.49))/28
    d=Vector((math.cos(a),math.sin(a)))
    d*=min(((1 if v>0 else -1)-impact[j])/v for j,v in enumerate(d))
    if all((d-e).length>.032 for e in rays): rays.append(d)
rays.sort(key=lambda v:math.atan2(v.y,v.x))
pieces=[]
for j,a in enumerate(rays):
    b=rays[(j+1)%len(rays)]
    left=right=impact
    stops=[rand(.024,.055)]
    while stops[-1]<.68:
        stops.append(min(.89,stops[-1]*rand(1.38,2.33)+rand(.004,.031)))
    stops.append(1.)
    if rng.random()<.33: stops.pop(-2)
    for k,f in enumerate(stops):
        span=.44*min(f-(stops[k-1] if k else 0),stops[k+1]-f) if f<1 else 0
        l=impact+a*(f+rand(-span,span))
        r=impact+b*(f+rand(-span,span))
        poly=[left,l,r]+([right] if k else [])
        if k>0 and rng.random()<.39: pieces.extend([poly[:3],[left,r,right]])
        else: pieces.append(poly)
        left,right=l,r
area=sum(sum(p.cross(poly[(i+1)%len(poly)]) for i,p in enumerate(poly))*.5 for poly in pieces)
assert abs(area-4)<.00001
# Split at every T junction first. Each shared segment gets a single irregular
# path, traversed in reverse by the adjoining plate. Keep each deviation inside the two
# triangles spanning the segment and the adjoining centers.
points=list({tuple(p):p for poly in pieces for p in poly}.values())
centers=[sum(poly,Vector((0,0)))/len(poly) for poly in pieces]
edges={}
perims=[]
for idx,poly in enumerate(pieces):
    perimeter=[]
    for a,b in zip(poly,poly[1:]+poly[:1]):
        direction=b-a
        pts=[a]+[p for p in points if 0<(p-a).dot(direction)<direction.length_squared
            and abs((p-a).cross(direction))<.00000012 and min((p-a).length,(p-b).length)>.00001]+[b]
        pts.sort(key=lambda p:(p-a).dot(direction))
        for x,y in zip(pts,pts[1:]):
            key=tuple(sorted((tuple(x),tuple(y))))
            edges.setdefault(key,[]).append(idx)
            perimeter.append((key,tuple(x)==key[0]))
    perims.append(perimeter)
paths={}
for key,ids in edges.items():
    a,b=map(Vector,key)
    length=(b-a).length
    path=[a]
    # Most cracks run straight. Give occasional long runs a single shallow
    # change of direction or one small chip. Limit deviation by local width.
    if len(ids)==2 and length>.048 and rng.random()<.57:
        center=centers[rng.choice(ids)]
        t=rand(.26,.78)
        base=a.lerp(b,t)
        direction=(b-a).normalized()
        def deflect(limit):
            travel=min(.18,limit/max(.0001,(center-base).length))
            return base.lerp(center,travel)
        if length>.125 and rng.random()<.21:
            # An asymmetric nick with an uninterrupted straight span on either side.
            width=min(.019,length*.075)
            path.extend([base-direction*width,deflect(width*.42),base+direction*width*.58])
        else:
            path.append(deflect(min(.016,rand(.018,.067)*length)))
    paths[key]=path+[b]
rough=[]
for perimeter in perims:
    line=[]
    for key,forward in perimeter:
        path=paths[key]
        line.extend(path[:-1] if forward else path[:0:-1])
    rough.append(line)
# Validate the outlines before asking Bullet to simulate the plates.
from mathutils.geometry import intersect_line_line_2d
total=0
for line in rough:
    segments=list(zip(line,line[1:]+line[:1]))
    area=sum(a.cross(b) for a,b in segments)/2
    assert area>0
    total+=area
    for i,(a,b) in enumerate(segments):
        for j,(c,d) in enumerate(segments[:i]):
            if i-j in (1,len(line)-1): continue
            assert intersect_line_line_2d(a,b,c,d) is None, (i,j,line)
assert abs(total-4)<.00001, total
print('edge segments',len(edges),'corners',sum(map(len,rough)),flush=True)

objs=[]
visuals=[]
vertices=[]
mat=bpy.data.materials.new('Optical glass')
mat.use_nodes=True
bsdf=mat.node_tree.nodes.get('Principled BSDF')
bsdf.inputs['Transmission Weight'].default_value=.91
bsdf.inputs['Roughness'].default_value=.065
bsdf.inputs['IOR'].default_value=1.51
def plate(poly,center,origin,index,scale):
    n=len(poly)
    shape=[(*((v-center)*scale),z) for z in (-.0045,.0045) for v in poly]
    faces=[tuple(reversed(range(n))),tuple(range(n,2*n))]
    for i in range(n):
        j=(i+1)%n
        faces.append((i,j,j+n,i+n))
    mesh=bpy.data.meshes.new('Plate')
    mesh.from_pydata(shape,[],faces)
    mesh.materials.append(mat)
    uv=mesh.uv_layers.new()
    for loop in mesh.loops:
        pos=mesh.vertices[loop.vertex_index].co+origin
        uv.data[loop.index].uv=(.5+pos.x*.5,.5-pos.y*.5)
    obj=bpy.data.objects.new('Shard.%03d'%index,mesh)
    scene.collection.objects.link(obj)
    obj.location=origin
    obj.rotation_mode='QUATERNION'
    return obj

for index,poly in enumerate(pieces):
    center=centers[index]
    origin=Vector((*center,0))
    obj=plate(poly,center,origin,index,.996)
    obj.name='Proxy.%03d'%index
    obj.hide_render=True
    obj.display_type='WIRE'
    visual=plate(rough[index],center,origin,index,1.)
    visual.parent=obj
    visual.location=(0,0,0)
    visuals.append(visual)
    mesh=obj.data
    bevel=visual.modifiers.new('Polished perimeter','BEVEL')
    bevel.width=.00125
    bevel.segments=2
    bpy.context.view_layer.objects.active=obj
    bpy.ops.rigidbody.object_add()
    rb=obj.rigid_body
    rb.collision_shape='CONVEX_HULL'
    rb.mesh_source='BASE'
    rb.use_margin=True
    rb.collision_margin=.00001
    rb.mass=max(.003,mesh.polygons[0].area*3)
    rb.restitution=.26
    rb.linear_damping=.17
    rb.angular_damping=.22
    # Two kinematic frames impart linear and angular velocity to Bullet.
    rad=(center-impact).normalized()
    size=mesh.polygons[0].area
    v=Vector((rad.x*.48,rad.y*.48-.15,rand(-1.18,1.64)))*rand(.63,1.35)
    if size<.004: v.z*=1.54
    axis=Vector((rand(-1,1),rand(-1,1),rand(-1,1))).normalized()
    angle=rand(.6,2.5)*(2 if size<.004 else 1)
    for frame in (1,2,3):
        obj.location=origin+v*((frame-1)/60)
        obj.rotation_quaternion=Quaternion(axis,angle*(frame-1)/60)
        for prop in ('location','rotation_quaternion'): obj.keyframe_insert(data_path=prop,frame=frame)
    for frame in (1,3,4):
        rb.kinematic=frame<4
        rb.keyframe_insert(data_path='kinematic',frame=frame)
    objs.append((obj,origin))
world=scene.rigidbody_world
world.substeps_per_frame=5
world.solver_iterations=15
world.point_cache.frame_end=scene.frame_end
scene.frame_set(1)
deps=bpy.context.evaluated_depsgraph_get()
for idx,(obj,origin) in enumerate(objs):
    m=visuals[idx].evaluated_get(deps).data
    m.calc_loop_triangles()
    for tri in m.loop_triangles:
        for j in tri.vertices:
            v=m.vertices[j].co
            vertices.append(struct.pack('<12f',*v,idx,*tri.normal,0,*origin,(origin.xy-impact).length))
frames=[]
for f in range(1,scene.frame_end+1):
    scene.frame_set(f)
    row=[]
    for obj,origin in objs:
        loc,rot,_=obj.matrix_world.decompose()
        assert all(math.isfinite(x) for x in loc)
        row.append(struct.pack('<8f',*loc,0,rot.x,rot.y,rot.z,rot.w))
    frames.extend(row)
    if f in (1,4,16,38):
        values=[(obj.matrix_world.translation-o).length for obj,o in objs]
        print('frame',f,'mean/max displacement',sum(values)/len(values),max(values),flush=True)
with (root/'Glass.bin').open('wb') as out:
    out.write(struct.pack('<4I',len(vertices),len(objs),scene.frame_end,1))
    out.writelines(vertices)
    out.writelines(frames)
print(len(objs),'shards',len(vertices),'vertices',flush=True)
scene.frame_set(1)
bpy.ops.wm.save_as_mainfile(filepath=str(root/'Impact.blend'),compress=True)
