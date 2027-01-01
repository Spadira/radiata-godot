"""Model files: rooms, figures, things, effects. A chain of pieces, the last one (FSS) is the scene tree. A file is known by the letters of its first piece; all are the same format. Chapter: docs/formats/models.md"""
from common import S, mark, need
import pictures

KINDS=('FPS','FSS','PSFD','RMAC','DNAL','TGIL','LCTP','XBDC','NDNC','PCDC','WCDC')          # letters a file can begin with
UNPACK={0:4,1:2,2:1,4:8,5:4,6:2,8:12,9:6,10:3,12:16,13:8,14:4,15:2}           # bytes of one element, by the low 4 bits of the VIF command
SIZE={'i':4,'I':4,'f':4,'H':2,'h':2,'B':1,'b':1,'Q':8}
class Out(list):
    """list of (place, length, what)"""
    def add(s,p,n,w):
        if n: s.append((p,n,w))
    def fields(s,d,base,table,name):
        """a structure of fixed places. table: 'offset:type:count:name', words between spaces; answers {name: value}"""
        v={}
        for f in table.split():
            o,t,n,w=f.split(':'); o=int(o,16); n=int(n); x=S('<%d%s'%(n,t),d,base+o)
            v[w]=x[0] if n==1 else x; s.add(base+o,SIZE[t]*n,name+' '+w)
        return v

# ---- heads of fixed form -------------------------------------------------------------------------------------------------
PIECE='0:I:1:tag 4:I:1:bytes 8:I:1:back c:I:1:next'
MESH=('0:I:1:solid_part 4:I:1:clear_part 8:I:1:pictures c:f:3:middle 18:f:1:radius 1c:f:3:lowest_corner 28:f:3:highest_corner 34:I:1:piece_count 38:I:1:materials 3c:B:1:layer_kind 3d:B:1:writes_depth '
      '3e:B:1:lit 3f:B:1:exact_cut 40:I:1:picture_count 44:I:1:picture_scrolls 48:I:1:picture_strips 4c:I:1:palette_blends 50:I:1:wanted_pictures 54:H:1:surface_flags 56:B:1:extra_layer_count')
BATCH=('0:I:1:VIF_unpack_head 4:H:1:piece_bytes 6:H:1:first_corner_row 8:H:1:strip_count a:H:1:strip_lengths_row c:h:3:middle 12:h:1:radius 14:H:1:piece_flags 16:H:1:corner_count 18:H:1:places_start 1a:H:1:normals_start '
       '1c:H:1:texture_places_start 1e:H:1:colours_start 20:H:1:strip_lengths_start 22:H:1:strip_length_bytes 24:H:4:extra_rows 2c:H:4:extra_codes')
MATERIAL=('c:I:1:VIF_unpack 10:I:4:register_tag 20:I:1:blend_register 24:I:1:light_kind 28:I:1:blend_register_number 2c:I:1:no_depth_write 30:I:2:palette_load 38:I:1:palette_load_number 3c:I:1:light_power '
          '40:I:2:picture_register 48:I:1:picture_register_number 50:f:3:shine 60:I:4:strip_tag 70:I:4:fan_tag 80:I:1:drawn_sides 84:I:1:has_second_layer 88:I:1:picture_number 8c:I:1:palette_number '
          '90:I:1:second_blend_register 94:f:1:relief_height 98:I:1:second_blend_register_number 9c:I:1:second_no_depth_write a0:I:2:second_palette_load a8:I:1:second_palette_load_number b0:I:2:second_picture_register '
          'b8:I:1:second_picture_register_number c0:I:4:second_strip_tag d0:I:4:second_fan_tag e0:I:1:projected_layer_wanted e4:I:1:extra_layer_wanted e8:I:1:second_picture_number ec:I:1:second_palette_number')
ENTRY='0:I:1:next_entry 4:h:1:entry_kind 6:h:1:picture_number 8:I:1:file_key c:I:1:piece_key 28:i:1:picture_data'
NODE=('0:H:1:entry_bytes 2:H:1:name_place 4:i:1:parent_node 8:I:1:mesh_place c:H:1:child_count e:B:1:node_family f:B:1:node_kind 10:I:1:lamp_bits 14:I:1:taken_from_parent 18:I:1:shares_mesh_of 1c:I:1:node_marks 20:f:1:opacity '
      '24:f:4:turn 34:f:3:place 40:f:1:place_w 44:f:3:size 50:f:1:size_w 54:f:4:own_turn 64:f:3:own_place 70:f:1:own_place_w 74:f:3:own_size 80:f:1:own_size_w 84:I:1:name_sum 88:I:1:sub_pictures')
SHADOW=('0:B:1:only_marked_pixels 1:B:1:uses_lamp_strength 2:B:1:most_lamps 3:B:1:plane_kind 4:B:1:weakens_with_height 5:B:3:body_colour 8:f:1:radius_factor c:f:4:plane 1c:f:1:plane_lift 20:f:1:side_distance 24:f:1:start_height '
        '28:f:1:darkness_percent 2c:f:1:weakening')                              # 30 (hex) bytes before the name, only with floor shadows
LIGHT=('0:B:1:lamp_kind 1:B:1:direction_from_place 2:B:1:fading_counts 3:B:1:always_counts 4:I:1:looks_at_node 8:f:3:colour 14:f:1:strength 18:f:2:cone_angles 20:f:1:fading_radius 24:f:2:cone_numbers 2c:f:1:least_share '
       '30:f:1:reach 34:I:1:lamp_bits 38:B:1:fading_kind 39:B:1:throws_shadow 3a:B:1:ends_at_reach 3b:B:1:per_corner 3c:f:1:shadow_darkness 40:B:1:also_per_object 41:B:1:gives_direction 42:B:1:only_from_above')
# pieces that are one small structure, by tag: (bytes, kinds of node that use it, fields)
SMALL={
 'RMAC':(0x20,(3,),'0:f:1:view_angle 4:I:1:target_node 8:f:1:near c:f:1:far 10:f:1:depth_share 14:I:1:has_near_and_far'),
 'TGIL':(0x50,(2,),LIGHT),
 'PRGL':(0x50,(7,),'0:I:1:level_count 4:f:8:level_from 24:f:8:level_to'),
 'PSFD':(0x10,(12,),'0:f:1:radius 4:f:1:friction 8:f:1:bounce'),
 'PCDC':(0x10,(0x18,),'0:f:1:radius 4:f:1:length 8:f:1:speed_loss'),
 'LPDC':(0x10,(0x1a,),'0:I:1:mark_of_newer_form 4:f:1:speed_loss'),
 'XBDC':(0x20,(0x1e,),'0:I:1:mark_of_newer_form 4:f:3:half_sides_x_z_y 10:f:1:speed_loss'),
 'PLDC':(0x10,(0x20,),'0:I:1:mark_of_newer_form 4:f:1:speed_loss 8:f:2:half_sides'),
 'WCDC':(0x10,(0x1b,),'0:f:1:strength 4:f:1:random_strength 8:f:1:radius c:f:1:reach'),
 'WWDC':(0x10,(0x1d,),'0:f:1:strength 4:f:1:random_strength'),
 'PLCO':(0x10,(0x1f,),'0:f:2:half_sides 8:B:1:front_only'),
 'LFVW':(0x50,(0x12,),'0:B:1:twists 1:B:1:points_round 2:B:1:rings 3:B:1:over_everything 4:B:1:blend_kind 8:f:1:wave_strength c:f:1:wave_count 10:f:1:wave_start 14:f:1:twist 18:f:1:radius_growth 1c:f:1:outer_strength 20:f:1:inner_radius 24:f:1:outer_radius 28:f:4:inner_colour 38:f:4:outer_colour 48:f:2:zoom'),
 'LFLB':(0x40,(0x13,),'0:B:1:cells_across 1:B:1:cells_down 2:B:1:over_everything 3:B:1:blend_kind 4:f:1:wave_strength 8:f:1:wave_count c:f:1:wave_start 1c:f:2:half_sides 24:f:4:colour 34:f:2:zoom')}
# LCTP, piece of particles; names as in tools/py/particles.py, pm = width of the random part
PTCL=('0:i:1:death_node 4:i:1:carrier_node 8:i:1:follow_node c:i:1:timed_node 10:i:1:mesh_node 14:I:1:picture 18:i:1:most_particles 1c:B:1:pieces_each 1d:B:1:drawing_kind 1e:B:1:store_kind 1f:B:1:head_start_kind 20:f:1:margin 24:f:1:stretch '
      '28:i:1:special_number 2c:B:1:stays_with_camera 2d:B:1:tail_colour_kind 2e:B:1:in_light 2f:B:1:blend_kind 31:B:1:shares_carrier 32:h:1:picture_number 34:f:1:tail_fade 38:f:4:tail_colour 48:f:4:tail_colour_end 58:f:1:light_share 5c:I:1:lamp_bits '
      '60:f:1:head_start 64:f:1:tail_far 68:B:1:end_kind 69:B:1:takes_pushers 6a:B:1:takes_walls 6b:B:1:carrier_follows 6c:B:1:thinned_far 6d:B:1:rests_unseen 6e:B:1:layer 6f:B:1:at_death 70:B:1:death_count 71:B:4:death_gives 75:B:1:birth_shape '
      '76:B:1:circles 77:B:1:angle_kind 78:B:1:at_birth 79:B:1:birth_count 7a:B:7:birth_gives 81:B:1:timed 82:B:1:timed_count 83:B:4:timed_gives 87:B:1:moved_on 88:B:1:along_way 8c:f:1:moved_on_time 90:f:1:timed_every 94:f:1:timed_speed 98:f:1:end_number '
      '9c:f:1:thinning_distance a0:f:1:unseen_time a4:f:1:rate a8:f:1:evenness ac:f:3:shape_sides b8:f:1:shape_number bc:f:2:angles c4:f:2:angles_pm cc:f:3:radii d8:f:3:radii_pm e4:f:1:off_mesh e8:B:1:radii_kind e9:B:1:speed_kind ea:B:1:angle_speed_kind '
      'eb:B:1:radii_speed_kind ec:f:3:speed f8:f:3:speed_pm 104:f:3:speed_from_middle 110:f:2:angle_speed 118:f:2:angle_speed_pm 120:f:3:radii_speed 12c:f:3:radii_speed_pm 138:f:1:own_speed_share 13c:B:1:speed_as_room 13d:B:1:takes_own_speed '
      '13e:B:1:stands_still 13f:B:1:acceleration_as_room 140:B:1:acceleration_kind 141:B:1:angle_acceleration_kind 142:B:1:radii_acceleration_kind 143:B:1:colour_kind 144:f:3:acceleration 150:f:3:acceleration_pm 15c:f:1:acceleration_share '
      '160:f:2:angle_acceleration 168:f:2:angle_acceleration_pm 170:f:3:radii_acceleration 17c:f:3:radii_acceleration_pm 188:f:4:colour 198:f:4:colour_pm 1a8:B:1:turn_kind 1a9:B:1:turn_speed_kind 1aa:B:1:size_kind 1ab:B:1:size_speed_kind 1ac:f:2:turn '
      '1b4:f:2:turn_speed 1bc:f:2:size 1c4:f:2:size_speed 1cc:B:1:fade_kind 1cd:B:1:fade_change_kind 1ce:B:1:version 1cf:B:1:ends_itself 1d0:B:1:dims_colour 1d1:B:1:dims_opacity 1d2:B:1:dim_kind 1d3:B:1:dims_by_angle 1d4:B:1:only_marked_pieces '
      '1d5:B:1:tail_way 1d6:B:1:screen_number_kind 1d8:f:4:fade 1e8:f:4:fade_pm 1f8:f:4:fade_change 208:f:1:emits_for 20c:f:1:gone_after 210:f:1:dim_number 214:f:2:dim_angles 21c:f:2:screen_number 224:f:1:screen_stretch 228:f:2:screen_shift '
      '230:f:2:leaf_first 238:f:2:leaf_second 240:H:1:command_count 242:h:1:body_count 244:I:1:commands_place 248:B:1:first_picture 249:B:1:more_pictures 24a:B:1:picture_step 24b:B:1:leaf_first_kind 24c:B:1:leaf_second_kind')

# ---- pictures ------------------------------------------------------------------------------------------------------------
def film(L,d,p,size,start,places):
    """piece FISA: a picture that changes like a film"""
    n,mode,total=S('<HHI',d,p+16); L.add(p+16,8,'FISA picture_count, what follows the last, round_length'); L.add(p+24,8*n,'FISA table: place of a picture, how long')
    t=0
    for i in range(n):
        a,b=S('<2I',d,p+24+8*i); need(start+a-16 in places,'film picture'); t+=b
    need(t==total and mode<3 and 8+8*n<=size,'film length')
def layouts(L,d,p,size):
    """piece FISP: how the pictures of particles are cut out of the sheet and drawn"""
    h=p+16; n,=S('<I',d,h); L.add(h,4,'FISP layout_count'); L.add(h+4,4*n,'FISP place of each layout'); e=h+4+4*n
    for i in range(n):
        q=h+S('<I',d,h+4+4*i)[0]; need(q>=e,'layout order'); v=L.fields(d,q,'0:B:1:frame_count 1:B:1:layer_count 3:B:1:end_way 4:I:1:round_length 8:H:1:width a:H:1:height c:B:4:layer_blends 1c:I:1:VIF_unpack 20:I:1:layers 24:I:1:frames 28:I:1:rows_of_a_layer','FISP')
        f,l=v['frame_count'],v['layer_count']; need(v['VIF_unpack']==0x6c0902e0 and (v['layers'],v['frames'],v['rows_of_a_layer'])==(l,f,5*f),'layout head')
        L.add(q+2,1,'FISP sub_palette'); L.add(q+0x2c,4,'unused: fourth word of the row, no program reads it')
        need(S('<4I',d,q+0x30)==(2,0x10000000,0xe,0),'layout tag'); L.add(q+0x30,16,'FISP GIF tag'); need(S('<I',d,q+0x48)[0]==6 and S('<I',d,q+0x58)[0]==6,'TEX0'); L.add(q+0x40,32,'FISP register TEX0_1, twice')
        need(S('<4I',d,q+0x60)==(1,0x10000000,0xe,0),'layout tag 2'); L.add(q+0x60,16,'FISP GIF tag of the blending'); L.add(q+0x70,0x40,'FISP register ALPHA_1 of each of 4 layers')
        c,=S('<I',d,q+0xbc); need(c==0x6c0002e9|(5*f*l&255)<<16,'frames unpack %x'%c); L.add(q+0xbc,4,'FISP VIF UNPACK of the frames'); t=0
        for k in range(f*l):
            L.fields(d,q+0xc0+0x50*k,'0:f:2:first_corner 8:I:1:zero c:f:1:show_time 10:f:2:second_corner 18:I:1:zero 1c:f:1:show_time_again 20:f:4:first_texture_place 30:f:4:second_texture_place 40:f:4:tint','FISP frame')
            if k<f: t+=S('<f',d,q+0xcc+0x50*k)[0]
        need(abs(t-v['round_length'])<1,'round length'); e=q+0xc0+0x50*f*l
    need(e<=h+size,'end of layouts')
def chain(L,d,p,end):
    """pictures one behind the other: FIS, then further FIS and FISA, or FISP. Answers where the chain ends"""
    start=p; places=set(); back=dots=0; seen=[]
    while 1:
        need(p+16<=end,'chain'); t,n,way,step=S('<4s3I',d,p); need(p+16+n<=end and (way==back or t==b'FISP' and way==16+dots),'chain back')      # the way back of FISP is only the bytes of the dots: a slip of the tool, nobody reads it
        if t!=b'FIS\0': L.fields(d,p,PIECE,'picture piece')
        elif S('<I',d,p+28)[0]: dots=S('<I',d,p+16+S('<I',d,p+28)[0]+4)[0]
        seen.append((t,p,n)); places.add(p)
        if not step: break
        back=step; p+=back
    for t,q,n in seen:
        if t==b'FIS\0': L+=pictures.fis(d,q)[0]
        elif t==b'FISA': film(L,d,q,n,start,places)
        elif t==b'FISP': layouts(L,d,q,n)
        else: need(False,'picture piece %r'%t)
    return p+16+n
def picture_entry(L,d,p,end,known):
    """entry of a picture. Kind 0: the chain lies 30 (hex) behind it; 1: in another file, by two numbers; 4: at a distance"""
    v=L.fields(d,p,ENTRY,'picture entry'); k=v['entry_kind']
    if k==0: known[p+0x30]=chain(L,d,p+0x30,end)
    elif k==4: known.setdefault(p+v['picture_data']-16,None)
    else: need(k==1,'entry kind %d'%k)
    return v

# ---- meshes --------------------------------------------------------------------------------------------------------------
EXTRA={2:'bone in the place',4:'for each corner {row of a bone, weight, row of a second bone, weight}',0xc:'shells {step, how many, 0, 0} {change of red, green, blue, opacity}',
       0xe:'shaking shells {step, how many, shake, start of the random numbers} {change of red, green, blue, opacity}',0x12:'texture places of the second layer',
       0x28:'copy of the screen {shift u, shift v, share of the normal, 0} {size u, size v, 0, 0}',0x2c:'edge opacity {opacity, 0, 0, added towards the edge}',
       0x30:'which of two shifts of the texture places {0 or 1, 0, 0, 0}',0x32:'which of two shifts of the texture places, second layer {0 or 1, 0, 0, 0}'}
NONE={6,8,0x10,0x14,0x16,0x1a,0x1c}                                              # codes without numbers of their own
def batch(L,d,p):
    """one piece of a mesh: head of 7 rows, material if bit 0 of the marks, then the packet for VU1. Answers head and VIF commands"""
    v=L.fields(d,p,BATCH,'mesh piece'); n=v['corner_count']; first=v['first_corner_row']; need(v['VIF_unpack_head']==0x6d078000,'head order')
    need(first==21+v['strip_count'] and v['strip_lengths_row']==21 and v['strip_length_bytes']==v['strip_count'],'strips'); q=p+0x40; end=p+v['piece_bytes']
    if v['piece_flags']&1:
        need(S('<I',d,q+12)[0]==0x6c0e8007,'material order'); v['m']=L.fields(d,q,MATERIAL,'material'); L.add(q+0x4c,4,'unused: upper half of the register number'); L.add(q+0xbc,4,'unused: upper half of the register number'); q+=0xf0
    at={v[k]:w for k,w in(('places_start','places of the corners'),('normals_start','normals'),('texture_places_start','texture places'),('colours_start','colours'),('strip_lengths_start','lengths of the strips')) if v[k]}
    rows={}
    for r,c in zip(v['extra_rows'],v['extra_codes']):
        if c in NONE or c==2: need(r==0 or c==2,'row of code %x'%c)
        elif c: rows[r]=EXTRA[c]
    mask=0; row=(0,)*4; got=set()
    while q<end:
        c,=S('<I',d,q); k=c>>24&0x7f; m=(c>>16&255) or 256
        if k>=0x60:
            size=UNPACK[k&15]*m; r=c&0x3ff; w=at.get(q+4-p)
            if w: need(m==(v['strip_count'] if w[:3]=='len' else n) and r==(21 if w[:3]=='len' else first+dict(n=0,t=1,c=2,p=3)[w[0]]),w)
            else: w=rows.get(r); need(w is not None,'unpack to %d'%r)
            got.add(w); L.add(q,4,'VIF UNPACK'); L.add(q+4,size,w+', format '+('V%d-%d'%((k>>2&3)+1,32>>(k&3))))
            if w[:3]=='len': need(sum(d[q+4:q+4+size])==n,'sum of the strips')
            L.add(q+4+size,-size&3,'unused: filling up to 4 bytes'); q+=4+(size+3&~3)
        elif k==1: L.add(q,4,'VIF STCYCL'); q+=4
        elif k==0x20: L.add(q,8,'VIF STMASK'); q+=8
        elif k==0x30: L.add(q,20,'VIF STROW'); q+=20
        else: need(c==0,'VIF %x'%c); q+=4
    need(q==end and got>=set(at.values()) and got>=set(rows.values()),'end of the piece'); return v
def mesh(L,d,p,size,known):
    """piece FPS: head, pieces, list of materials, moving pictures, entries of pictures with the pictures behind them"""
    h=p+16; end=h+size; v=L.fields(d,h,MESH,'mesh head'); q=h+0x60; count=0; mats=[]; heads=[]; numbers=set()
    need(sorted(x for x in(v['solid_part'],v['clear_part']) if x)[:1] in([0x60],[]),'first part')
    while S('<H',d,q+4)[0]:
        x=batch(L,d,q); heads.append((q-h,x))
        if 'm' in x: mats.append((q+0x40-h)//16); numbers.add(x['m']['picture_number'])
        q+=x['piece_bytes']; count+=1
    need(count==v['piece_count'],'pieces'); places={a for a,_ in heads}; need(all(v[k] in places or not v[k] for k in('solid_part','clear_part')),'parts'); L.add(q,20,'mesh: end of the pieces (length 0)')
    if v['materials']:
        m=h+v['materials']; n,=S('<I',d,m); need(set(S('<%dI'%n,d,m+4))<=set(mats),'list of materials'); L.add(m,4+4*n,'mesh list of materials: how many, places / 10h')
    if v['picture_scrolls']:
        m=h+v['picture_scrolls']; n,=S('<I',d,m); L.add(m,4,'mesh count of sliding pictures')
        for i in range(n): L.fields(d,m+4+0x30*i,'0:I:2:unused 8:I:1:picture_number c:I:4:source_rectangle 1c:I:2:target_place 24:I:1:shift_mode 28:I:1:effect_number 2c:f:1:camera_factor','sliding picture')
    if v['picture_strips']:
        m=h+v['picture_strips']; n,=S('<I',d,m); L.add(m,4,'mesh count of film pictures')
        for i in range(n): L.fields(d,m+4+0x10*i,'0:I:2:unused 8:I:1:picture_number c:I:1:effect_number','film picture')
    if v['palette_blends']:
        m=h+v['palette_blends']; n,=S('<I',d,m); L.add(m,4,'mesh count of palette blends'); m+=4
        for i in range(n):
            b=L.fields(d,m,'0:I:2:unused 8:I:1:effect_number c:f:1:share 10:h:1:picture_number 12:h:1:colour_count 14:h:1:changed_count 16:h:1:file_effect_number 18:I:1:colours_start 1c:I:1:entry_bytes','palette blend')
            a=m+b['colours_start']; L.add(a,16*b['colour_count'],'palette blend: plain colours, 4 floats'); a+=16*b['colour_count']; L.add(a,16*b['changed_count'],'palette blend: goals, 4 floats'); a+=16*b['changed_count']; L.add(a,b['changed_count'],'palette blend: numbers of the colours that change')
            a+=b['changed_count']; need(0<=m+b['entry_bytes']-a<16,'blend size'); L.add(a,m+b['entry_bytes']-a,'unused: filling'); m+=b['entry_bytes']
    a=v['pictures']; n=0; have=set()
    while a: e=picture_entry(L,d,h+a,end,known); have.add(e['picture_number']); a=e['next_entry']; n+=1
    need(n==v['picture_count'],'number of pictures'); v['pieces']=heads; return v

# ---- IDOM: what changes a mesh -------------------------------------------------------------------------------------------
def bits(d,p,n): return [d[p+i//8]>>(i%8)&1 for i in range(n)]
def modifier(L,d,p,size,kind,base,nodes):
    """piece IDOM; what is in it says the kind of the node: 40 bones, 41 face, 42 reflection, 44 shift of the texture places, 45 tint. base: head of the mesh it belongs to"""
    h=p+16; pieces=[x for _,x in base['pieces']]; end=h+size
    if kind==0x40:
        v=L.fields(d,h,'0:I:1:piece_count 4:I:1:bone_count 8:I:1:first_piece c:B:1:has_matrix_buffers','bones'); n=v['bone_count']; need(v['piece_count']==len(pieces) and v['first_piece']>=16+52*n,'bones'); L.add(h+16,4*n,'bones: node of each'); L.add(h+13,3,'unused: bytes behind the mark, left over'); L.add(h+16+4*n,48*n,'bones: matrix mesh -> bone, 12 floats')
        need(all(x<nodes for x in S('<%dI'%n,d,h+16)),'bone node'); q=h+v['first_piece']
        for x in pieces:
            e=L.fields(d,q,'0:H:1:entry_bytes 2:H:1:corner_count 4:H:1:weight_count 6:B:1:one_bone_each 8:I:1:bone_numbers_place c:I:1:weights_place','bones of a piece'); c=e['corner_count']; w=e['weight_count']
            need(c==x['corner_count'] and c+sum(d[q+16:q+16+c])==w and e['weights_place']+4*w<=e['entry_bytes'],'weights'); L.add(q+16,c,'bones of a piece: further bones of each corner'); L.add(q+7,1,'unused: byte behind the mark, left over'); a,b=e['bone_numbers_place'],e['weights_place']; need(a>=16+c and b>=a+w,'order'); L.add(q+16+c,a-16-c,'unused: filling'); L.add(q+a+w,b-a-w,'unused: filling'); L.add(q+e['bone_numbers_place'],w,'bones of a piece: numbers of bones'); L.add(q+e['weights_place'],4*w,'bones of a piece: weights'); q+=e['entry_bytes']
        need(q<=end,'end of bones'); return
    if kind==0x41: v=L.fields(d,h,'0:I:1:face_number 4:I:1:piece_count 8:I:1:changing_count c:I:1:first_piece 10:B:4:face_marks 14:f:1:strength 18:f:1:least_strength 1c:f:1:most_strength','face'); m=h+0x20
    elif kind==0x42: v=L.fields(d,h,'0:I:1:piece_count 4:I:1:changing_count 8:I:1:first_piece c:I:1:swaps_axes','reflection'); m=h+0x10
    elif kind==0x44: v=L.fields(d,h,'0:H:1:piece_count 2:H:1:changing_count 4:I:1:first_piece 8:f:2:shift 10:f:1:shine_factor 14:I:1:shift_mode','texture shift'); m=h+0x20
    elif kind==0x45: v=L.fields(d,h,'0:H:1:piece_count 2:H:1:changing_count 4:I:1:first_piece 8:f:4:colour_factors','tint'); m=h+0x20
    else: need(False,'modifier kind',kind)
    n=v['piece_count']; need(n==len(pieces),'pieces of the modifier %d %d'%(n,len(pieces))); L.add(m,(n+31)//32*4,'modifier: one bit for each piece'); on=bits(d,m,n); need(sum(on)==v['changing_count'],'bits'); q=h+v['first_piece']
    for i,(o,x) in enumerate(zip(on,pieces)):
        if not o: continue
        c,no,z=S('<3I',d,q); need(c<=x['corner_count'],'corners of the modifier'); L.add(q,4,'modifier piece corner_count'); L.add(q+8,4,'modifier piece entry_bytes')
        if kind==0x41:
            need(z==16+32*c,'face size'); L.add(q+4,4,'unused: face piece second word')
            for k in range(c): need(S('<I',d,q+16+32*k+28)[0]<x['corner_count'],'face corner')
            L.add(q+16,32*c,'face: {way of the place 3 floats, 0, way of the normal 3 floats, number of the corner} for 1 %')
        else:
            need(no==i and z==16+((2 if kind==0x42 else 1)*c+15&~15),'modifier piece'); L.add(q+4,4,'unused: number of the piece'); a=d[q+16:q+16+(2*c if kind==0x42 else c)]
            need(max(a[::2] if kind==0x42 else a)<x['corner_count'],'corner number'); L.add(q+16,len(a),'reflection: {number of the corner, key of its patch}' if kind==0x42 else 'modifier: numbers of the corners')
        q+=z
    need(q<=end,'end of the modifier')

# ---- other pieces --------------------------------------------------------------------------------------------------------
def particles(L,d,p,size,known,nodes):
    """piece LCTP: 250 (hex) bytes of numbers, numbers of bodies, program, picture"""
    h=p+16; v=L.fields(d,h,PTCL,'particles'); need(v['version']==6 and v['drawing_kind']<7 and v['store_kind']<7,'particles'); n=v['body_count']; need(all(0<=x<nodes for x in S('<%di'%n,d,h+0x250)),'bodies'); L.add(h+0x250,4*n,'particles: nodes of bodies'); c=v['command_count']
    if v['store_kind']==5 or c:
        a=h+v['commands_place']; need(a>=h+0x250+4*n and all(S('<I',d,a+20*i)[0]<42 for i in range(c)),'program'); L.add(a,20*c,'particles: program {command, 4 floats}')
    if v['picture']: picture_entry(L,d,h+v['picture'],h+size,known)
def hair(L,d,p,size,nodes):
    """piece NDNC: hair or cloth; points, links, bodies"""
    h=p+16; v=L.fields(d,h,'0:f:1:stiffness 4:f:3:push 10:h:1:point_count 12:h:1:link_count 14:h:1:body_count 16:B:1:turns_after_push 17:B:1:has_switch_node','hair'); q=h+0x18; n,m,b=v['point_count'],v['link_count'],v['body_count']
    if v['has_switch_node']: L.add(q,4,'hair: node that switches it off'); need(S('<I',d,q)[0]<nodes,'switch'); q+=4
    begins=[0]*n; counts=[]
    for i in range(n):
        x=L.fields(d,q,'0:I:1:bone_node 4:I:1:wall_node 8:f:1:weight c:f:1:radius 10:f:1:motion_pull 14:f:1:air_brake 18:f:1:turn_pull 1c:B:1:fixed 1d:B:1:falls 1e:B:1:braked 1f:B:1:pulled 20:B:1:stops_at_floor 21:B:1:link_count 22:B:1:begins_normal 23:B:1:takes_push','hair point'); need(x['bone_node']<nodes and x['wall_node']<nodes,'point'); counts.append(x['link_count']); q+=0x24
    long=m and d[q+0x1a]
    for i in range(m):
        x=L.fields(d,q,'0:I:1:first_point 4:I:1:other_point 8:f:1:stiffness c:f:1:radius 10:f:1:start_share 14:f:1:end_share 18:B:1:elastic 19:B:1:hits_bodies 1a:B:1:long_form'+(' 1b:B:1:body_bits 1c:f:3:body_shift 28:f:3:body_size' if long else ''),'hair link'); need(x['first_point']<n and x['other_point']<n,'link'); begins[x['first_point']]+=1; q+=0x34 if long else 0x1c
    need(begins==counts,'links of the points'); need(all(x<nodes for x in S('<%dI'%b,d,q)),'hair bodies'); L.add(q,4*b,'hair: nodes of its bodies'); q+=4*b; need(q<=h+size,'end of hair')
SHAPES=(('disc',0x28,'c:I:1:middle_colour 10:I:1:inner_colour 14:I:1:band_colour 18:I:1:rim_colour 1c:f:1:inner_radius 20:f:1:band_width 24:f:1:rim_width'),
        ('ring',0x34,'c:I:5:colours 20:f:1:hole_radius 24:f:4:widths'),
        ('polygon',0x1c,'c:I:1:colour 10:I:1:corner_count 14:f:1:radius 18:f:1:rim_width'),
        ('rays',0x38,'c:I:1:second_colour 10:I:1:first_colour 14:I:1:ray_count 18:I:1:points_per_ray 1c:f:1:least_length 20:f:1:most_length 24:f:1:extra_length 28:f:1:least_notch 2c:f:1:most_notch 30:f:1:extra_radius 34:f:1:point_angle'))
def flare(L,d,p,size):
    """piece FNEL: lens flare; discs, rings, polygons, rays"""
    h=p+16; v=L.fields(d,h,'4:I:1:colour 8:f:1:strength c:H:1:element_count e:B:1:scene_flag f:B:1:leaves_brightness','flare'); L.add(h,4,'unused: flare first word'); q=h+16
    for i in range(v['element_count']):
        k,=S('<I',d,q); need(k<4,'flare element'); name,long,table=SHAPES[k]; L.fields(d,q,'0:I:1:kind 4:f:1:place_on_line 8:f:1:opacity '+table,'flare '+name); q+=long
    need(q<=h+size,'end of flare')
def ground(L,d,p,size):
    """piece DNAL: grid of heights"""
    h=p+16; v=L.fields(d,h,'0:i:1:cell_width 4:i:1:cell_depth 8:i:1:columns c:i:1:rows 10:i:1:low_x 14:i:1:low_z 18:i:1:high_x 1c:i:1:high_z','ground'); n=2*v['columns']*v['rows']; need(32+n<=size<32+n+16,'heights %d %d'%(n,size)); L.add(h+32,n,'ground: heights, short, 7fff = none')

# ---- scene tree and file -------------------------------------------------------------------------------------------------
HEADS={4:'0:f:3:room_colour c:B:1:fog_on d:B:1:fog_far_value e:B:1:fog_near_value 10:I:1:fog_colour 14:i:1:fog_near 18:i:1:fog_far 1c:B:1:format 1d:B:1:says_what_it_takes',7:'0:I:1:copy_size',10:'0:I:1:joins_shadows',11:'0:I:1:copies_early',
       8:'0:f:1:strength 4:f:1:smaller_weight 8:I:1:colour c:B:1:level d:B:1:in_16_bits f:B:1:switched_on 10:B:1:only_marked',9:'0:f:1:strength 4:f:1:smaller_weight 8:I:1:colour c:B:1:level d:B:1:in_16_bits f:B:1:switched_on 10:B:1:only_marked'}
PARTS={4:'tree head',7:'copy of the screen',8:'soft glow',9:'bright glow',10:'shadow bodies',11:'copy of the screen'}
LENGTH={4:32,7:4,8:20,9:20,10:4,11:4}
def tree(L,d,p,size):
    """piece FSS: settings of the scene, then one entry for each node. Answers [(node, its kind)] and the format"""
    q=p+16; end=q+size; N=[]; form=0; count=0
    while 1:
        t,=S('<I',d,q); L.add(q,4,'tree: kind of part'); q+=4
        if t==1: break
        if t==2: L.add(q,1,'tree flags: 1 = nodes have names'); L.add(q+1,3,'unused: upper bytes of the flags, left over'); L.add(q+4,4,'tree node_count'); count,=S('<I',d,q+4); q+=8
        elif t==5: n,=S('<I',d,q); L.add(q,4,'tree: names of parts of another model, how many'); L.add(q+4,16*n,'tree: names of parts'); q+=4+16*n
        elif t==6:
            for i in range(32): L.fields(d,q+8*i,'0:I:1:camera_node 4:B:1:size_bits 5:B:1:view_kind','sub-picture')
            q+=256
        elif t==3:
            for i in range(count):
                v=L.fields(d,q,NODE,'node'); own=0x8c+(4 if form&255==11 else 0); v['at']=q
                if form&255==11: L.add(q+0x8c,4,'node entry_marks')
                if v['name_place']==own+0x30: L.fields(d,q+own,SHADOW,'node shadow')
                else: need(v['name_place']==own,'name place')
                nm=d[q+v['name_place']:q+v['name_place']+16]; L.add(q+v['name_place'],16,'node name, 16 letters'); s=0
                for b in nm:
                    if not b: break
                    s+=b-256*(b>127)
                need(v['name_sum']==s&0xffffffff,'sum of the name'); a=q+v['name_place']+16; L.add(a,4*v['child_count'],'node: numbers of its children'); v['children']=S('<%dI'%v['child_count'],d,a); need(a+4*v['child_count']==q+v['entry_bytes'],'entry bytes'); need(v['parent_node']<max(i,1),'parent'); N.append(v); q+=v['entry_bytes']
            for i,v in enumerate(N):
                need(all(c<count and N[c]['parent_node']==i for c in v['children']),'children')
        else:
            need(t in LENGTH,'part %d'%t); v=L.fields(d,q,HEADS[t],PARTS[t])
            if t==4: form=v['format']|v['says_what_it_takes']<<8; need(form in(0x10a,0x10b),'format'); L.add(q+15,1,'unused: byte behind the fog values, left over')
            q+=LENGTH[t]
    need(q<=end<q+16,'end of the tree'); return N
MODIFIERS=(0x40,0x41,0x42,0x43,0x44,0x45,0x46,0x47)
def model(d):
    """a whole model file"""
    L=Out(); P={}; p=0; back=0; known={}
    while 1:
        v=L.fields(d,p,PIECE,'piece'); need(v['back']==back and p+16+v['bytes']<=len(d),'chain of pieces'); P[p]=(d[p:p+4].rstrip(b'\0').decode('ascii'),v['bytes']); last=p
        if not v['next']: break
        back=v['next']; need(back==16+v['bytes'],'step'); p+=back
    need(P[last][0]=='FSS' and last+16+P[last][1]==len(d),'last piece'); N=tree(L,d,last,P[last][1]); M={}; used={last}; at={}
    for i,v in enumerate(N):                                                        # which piece belongs to which node
        k=v['node_kind']; q=v['mesh_place']
        if v['node_family'] in(1,3) and k!=7 or k in(6,9) or k in(1,8) and v['shares_mesh_of']: continue
        need(q in P,'node %d without a piece'%i); at[i]=q; used.add(q); t,n=P[q]
        if k in(1,8): need(t=='FPS','mesh'); M[i]=mesh(L,d,q,n,known)
        elif k in MODIFIERS: need(t=='IDOM','modifier'); modifier(L,d,q,n,k,M[v['parent_node']],len(N))
        elif k==10: need(t=='LCTP','particles'); particles(L,d,q,n,known,len(N))
        elif k==5: need(t=='DNAL','ground'); ground(L,d,q,n)
        elif k==0x17: need(t=='NDNC','hair'); hair(L,d,q,n,len(N))
        elif k==0x16: need(t=='FNEL','flare'); flare(L,d,q,n)
        else: need(k in SMALL.get(t,(0,(),''))[1] and n==SMALL[t][0],'piece %s of kind %x'%(t,k)); L.fields(d,q+16,SMALL[t][2],t); L.add(q+0x28,8 if t=='RMAC' else 0,'unused: last two words of a camera')
    need(used==set(P),'pieces nobody uses: %s'%[P[x] for x in P if x not in used][:4]); need(all(x is not None for x in known.values()),'shared picture not found')
    for i,v in enumerate(N):
        if v['node_kind'] in(1,8) and v['shares_mesh_of']: need(v['shares_mesh_of'] in M,'shared mesh')
    return L
READERS={'scene':(mark(*KINDS),model)}
