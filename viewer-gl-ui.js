// WebGL: шейдеры, слои, тайлы, туман войны и обновление цветов.
import {
  canvas,
  gl,
  schedule,
  thematicComponents,
  tileSourceNeedsImage,
  view,
  viewerState,
} from './viewer-core.js?v=population-losses-modular-20261220';
import {TERRAIN_FIELD_CONFIG} from './ui.js?v=population-losses-modular-20261220';

export function compile(type, source) {
  const shader = gl.createShader(type);
  gl.shaderSource(shader, source);
  gl.compileShader(shader);
  if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(shader));
  return shader;
}

export function setupGL() {
  const vertex = compile(
    gl.VERTEX_SHADER,
    `#version 300 es
  void main(){vec2 p=vec2((gl_VertexID<<1)&2,gl_VertexID&2);gl_Position=vec4(p*2.-1.,0.,1.);}`,
  );
  const fragment = compile(
    gl.FRAGMENT_SHADER,
    `#version 300 es
  precision highp float;
  precision highp int;
  precision highp sampler2DArray;
  uniform sampler2DArray uIds;
  uniform sampler2D uTileSlots;
  uniform sampler2D uTypes;
  uniform sampler2D uColors;
  uniform sampler2D uSlot1;
  uniform sampler2D uSlot2;
  uniform sampler2D uSlot3;
  uniform sampler2D uSlotCount;
  uniform sampler2D uSlotBounds;
  uniform bool uSplitResources;
  uniform sampler2D uOccupationColors;
  uniform sampler2D uNeutralMarkers;
  uniform sampler2D uTerrain;
  uniform sampler2D uFogVisibility;
  uniform vec2 uViewport,uOffset,uMapSize,uPickPoint;
  uniform vec4 uRegion;
  uniform float uScale;
  uniform vec2 uDpr;
  uniform int uTileSize,uColumns,uSelected,uRouteIds[50],uRouteCount;
  uniform bool uPick,uShowOccupation,uShowNeutral,uFogEnabled;
  out vec4 color;
  ivec4 bytesAt(ivec2 p){
    if(any(lessThan(p,ivec2(0)))||any(greaterThanEqual(p,ivec2(uMapSize))))return ivec4(0);
    ivec2 tile=p/uTileSize;
    int slot=int(round(texelFetch(uTileSlots,tile,0).r*255.))-1;
    if(slot<0)return ivec4(0);
    return ivec4(round(texelFetch(uIds,ivec3(p%uTileSize,slot),0)*255.));
  }
  int idAt(ivec2 p){ivec4 b=bytesAt(p);return (b.r<<16)|(b.g<<8)|b.b;}
  int kindAt(ivec2 p){
    int id=idAt(p);
    if(id==0)return 0;
    int kind=int(round(texelFetch(uTypes,ivec2(id%256,id/256),0).r*255.));
    return kind==3?2:kind;
  }
  void main(){
    vec2 screen=vec2(gl_FragCoord.x/uDpr.x,(uViewport.y-gl_FragCoord.y)/uDpr.y);
    ivec2 p=ivec2(floor(uPick?uPickPoint:(screen-uOffset)/uScale));
    if(any(lessThan(vec2(p),uRegion.xy))||any(greaterThanEqual(vec2(p),uRegion.zw))){
      // За границей карты — цвет моря, иначе на телефоне сверху и снизу чёрные поля.
      color=uPick?vec4(0.,0.,0.,1.):vec4(.282353,.388235,.439216,1.);return;
    }
    ivec4 bytes=bytesAt(p); int id=(bytes.r<<16)|(bytes.g<<8)|bytes.b;
    if(uPick){color=vec4(vec3(bytes.rgb)/255.,1.);return;}
    if(id==0){color=vec4(.063,.063,.063,1.);return;}
    int kind=kindAt(p);
    // Lakes keep their own ID/type but use the same fill as rivers.
    int rawKind=int(round(texelFetch(uTypes,ivec2(id%256,id/256),0).r*255.));
    const vec3 riverColor=vec3(31./255.,135./255.,173./255.);
    vec3 base=kind==1?vec3(1.,.905882,.839216):rawKind==3?riverColor:vec3(.282353,.388235,.439216);
    vec4 thematic=texelFetch(uColors,ivec2(id%256,id/256),0);
    if(uSplitResources){
      int slotCount=int(round(texelFetch(uSlotCount,ivec2(id%256,id/256),0).r*255.));
      if(slotCount>0){
        vec4 bounds=texelFetch(uSlotBounds,ivec2(id%256,id/256),0);
        float localX=(float(p.x)-bounds.x)/max(bounds.z,1.);
        float localY=(float(p.y)-bounds.y)/max(bounds.w,1.);
        float splitT=clamp((localX+localY)*.5,0.,1.);
        vec4 slot1=texelFetch(uSlot1,ivec2(id%256,id/256),0);
        vec4 slot2=texelFetch(uSlot2,ivec2(id%256,id/256),0);
        vec4 slot3=texelFetch(uSlot3,ivec2(id%256,id/256),0);
        if(slotCount==1)thematic=slot1;
        else if(slotCount==2)thematic=splitT<.5?slot1:slot2;
        else thematic=splitT<1./3.?slot1:(splitT<2./3.?slot2:slot3);
      }
    }
    if(thematic.a>.5&&rawKind!=3)base=thematic.rgb;

    // Multiply at 60% opacity. Packed darkness already includes source alpha;
    // transparent/white relief is neutral. Sampling stays in map coordinates.
    float reliefDarkness=float(bytes.a&127)/127.;
    if(rawKind!=3)base*=1.-.4*reliefDarkness;

    // Selection colors are composited at 50% opacity over the standard fill.
    if(id==uSelected){
      vec3 selectedFill=kind==1?vec3(1.,.94902,.55):vec3(.55,.82,.92);
      base=mix(base,selectedFill,.5);
    }
    bool routeSelected=false;
    for(int i=0;i<50;i++)if(i<uRouteCount&&id==uRouteIds[i])routeSelected=true;
    if(routeSelected)base=mix(base,vec3(1.,.86,.38),.64);

    vec4 occupation=texelFetch(uOccupationColors,ivec2(id%256,id/256),0);
    if(occupation.a>.5&&uShowOccupation&&mod(float(p.x+p.y),12.)<2.)base=mix(base,occupation.rgb,.92);

    // Ничейные провинции с нейтральным маркером помечены чёрной диагональной
    // штриховкой; направление противоположно штриховке оккупации.
    vec4 neutral=texelFetch(uNeutralMarkers,ivec2(id%256,id/256),0);
    if(neutral.a>.5&&uShowNeutral&&mod(float(p.x-p.y+720000),12.)<2.)base=mix(base,vec3(0.),.82);

    // Rivers are packed into the alpha channel of the same nearest-filtered
    // map texture, keeping them pixelated and avoiding a second canvas pass.
    // Sample only the original map texel: river width stays in map units
    // and scales with the terrain, without zoom-dependent dilation.
    bool river=kind==1&&(bytes.a&128)!=0;
    if(river)base=riverColor;

    // Measure the stroke in screen pixels, using the fractional position
    // inside the source texel so it stays fixed even when zoomed in.
    int lineStep=max(1,int(ceil(.75/uScale)));
    bool edge=idAt(p+ivec2(lineStep,0))!=id||idAt(p+ivec2(0,lineStep))!=id;
    // Coast stroke: one source texel, like the province border, but never
    // thinner than a pixel on screen. It used to ask for three screen pixels,
    // which made the sea edge four times heavier than every other stroke and
    // let it swallow small coastal provinces once the map was zoomed out.
    int borderStep=max(1,int(ceil(1./uScale)));
    bool coastEdge=kind!=0&&(
      kindAt(p+ivec2(borderStep,0))!=kind&&kindAt(p+ivec2(borderStep,0))!=0||
      kindAt(p-ivec2(borderStep,0))!=kind&&kindAt(p-ivec2(borderStep,0))!=0||
      kindAt(p+ivec2(0,borderStep))!=kind&&kindAt(p+ivec2(0,borderStep))!=0||
      kindAt(p-ivec2(0,borderStep))!=kind&&kindAt(p-ivec2(0,borderStep))!=0);
    if(coastEdge)base=kind==1?vec3(0.):vec3(.055,.18,.26);
    else if(edge)base=kind==1?vec3(0.):vec3(.055,.18,.26);

    // Terrain glyphs are map-space pixels, composited after relief, thematic
    // fills, selection, occupation hatching, rivers and borders. Labels/markers
    // are rendered by the later overlay canvas and remain above this pass.
    int terrain=int(round(texelFetch(uTerrain,ivec2(id%256,id/256),0).r*255.));
    if(kind==1&&terrain==3&&mod(float(p.x-p.y+120000),12.)<2.)base=mix(base,vec3(.12,.07,.07),.7);
    if(kind==1&&terrain!=0){
      bool mark=false;
      if(terrain==1){
        ivec2 cell=p/4;
        int h=(cell.x*73+cell.y*151+(cell.x*cell.y)%997*19)%997;
        ivec2 q=p%4;
        int dotX=h%2,dotY=(h/7)%2;
        mark=q.x>=dotX&&q.x<dotX+2&&q.y>=dotY&&q.y<dotY+2;
      }else if(terrain==2){
        int row=p.y/6;
        int x=(p.x+(row%2)*6)%12,y=p.y%6;
        int dashLength=3+(row*7)%3;
        mark=y==2&&x<dashLength;
      }else if(terrain==4){
        int column=p.x/5;
        int y=p.y%7;
        int h=(column*29+y*7)%11;
        mark=p.x%5==2&&y<3&&h%3!=0;
      }
      if(mark){
        vec3 multiplyColor=terrain==1?vec3(.50,.38,.32):terrain==2?vec3(.42,.30,.24):vec3(.55,.40,.62);
        base*=mix(vec3(1.),multiplyColor,.4);
      }
    }
    if(uFogEnabled&&texelFetch(uFogVisibility,ivec2(id%256,id/256),0).r<.5)base*=.8;
    color=vec4(base,1.);
  }`,
  );
  viewerState.program = gl.createProgram();
  gl.attachShader(viewerState.program, vertex);
  gl.attachShader(viewerState.program, fragment);
  gl.linkProgram(viewerState.program);
  if (!gl.getProgramParameter(viewerState.program, gl.LINK_STATUS))
    throw new Error(gl.getProgramInfoLog(viewerState.program));
  gl.deleteShader(vertex);
  gl.deleteShader(fragment);
  gl.useProgram(viewerState.program);
  viewerState.loc = Object.fromEntries(
    [
      'Ids',
      'Types',
      'Colors',
      'OccupationColors',
      'NeutralMarkers',
      'Terrain',
      'FogVisibility',
      'FogEnabled',
      'TileSlots',
      'Region',
      'Viewport',
      'Offset',
      'MapSize',
      'PickPoint',
      'Scale',
      'Dpr',
      'TileSize',
      'Columns',
      'Selected',
      'Pick',
      'ShowOccupation',
      'ShowNeutral',
      'RouteCount',
      'Slot1',
      'Slot2',
      'Slot3',
      'SlotCount',
      'SlotBounds',
    ].map(k => [k, gl.getUniformLocation(viewerState.program, `u${k}`)]),
  );
  viewerState.loc.RouteIds = gl.getUniformLocation(viewerState.program, 'uRouteIds[0]');
  viewerState.loc.SplitResources = gl.getUniformLocation(viewerState.program, 'uSplitResources');
  gl.uniform4f(viewerState.loc.Region, ...viewerState.region);
  gl.uniform1i(viewerState.loc.Ids, 0);
  gl.uniform1i(viewerState.loc.Types, 1);
  gl.uniform1i(viewerState.loc.TileSlots, 2);
  gl.uniform1i(viewerState.loc.Colors, 4);
  gl.uniform1i(viewerState.loc.OccupationColors, 5);
  gl.uniform1i(viewerState.loc.Slot1, 9);
  gl.uniform1i(viewerState.loc.Slot2, 10);
  gl.uniform1i(viewerState.loc.Slot3, 11);
  gl.uniform1i(viewerState.loc.SlotCount, 12);
  gl.uniform1i(viewerState.loc.SlotBounds, 13);
  gl.uniform1i(viewerState.loc.Terrain, 6);
  gl.uniform1i(viewerState.loc.FogVisibility, 7);
  gl.uniform1i(viewerState.loc.NeutralMarkers, 8);
  gl.uniform2f(viewerState.loc.MapSize, viewerState.width, viewerState.height);
  gl.uniform1i(viewerState.loc.TileSize, viewerState.tileSize);
  gl.uniform1i(viewerState.loc.Columns, viewerState.columns);
  const maxId = Math.max(...viewerState.provinces.keys());
  const typeRows = Math.ceil((maxId + 1) / 256),
    types = new Uint8Array(256 * typeRows);
  for (const p of viewerState.provinces.values()) types[p.id] = {land: 1, sea: 2, lake: 3}[p.kind];
  gl.activeTexture(gl.TEXTURE1);
  const typeTexture = gl.createTexture();
  gl.bindTexture(gl.TEXTURE_2D, typeTexture);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.R8, 256, typeRows, 0, gl.RED, gl.UNSIGNED_BYTE, types);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  gl.activeTexture(gl.TEXTURE0);
  viewerState.texture = gl.createTexture();
  gl.bindTexture(gl.TEXTURE_2D_ARRAY, viewerState.texture);
  gl.texStorage3D(gl.TEXTURE_2D_ARRAY, 1, gl.RGBA8, viewerState.tileSize, viewerState.tileSize, viewerState.cacheSlots);
  gl.texParameteri(gl.TEXTURE_2D_ARRAY, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D_ARRAY, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1);
  // Initialize every texel where the browser exposes clearTexImage. Some
  // WebGL2 implementations omit this optional entry point; partial uploads
  // still work there and untouched padding remains the background ID (0).
  if (typeof gl.clearTexImage === 'function') {
    gl.clearTexImage(gl.TEXTURE_2D_ARRAY, 0, gl.RGBA, gl.UNSIGNED_BYTE, new Uint8Array([0, 0, 0, 0]));
  }
  gl.activeTexture(gl.TEXTURE2);
  viewerState.tileSlotsTexture = gl.createTexture();
  gl.bindTexture(gl.TEXTURE_2D, viewerState.tileSlotsTexture);
  gl.texImage2D(
    gl.TEXTURE_2D,
    0,
    gl.R8,
    viewerState.columns,
    viewerState.rows,
    0,
    gl.RED,
    gl.UNSIGNED_BYTE,
    new Uint8Array(viewerState.columns * viewerState.rows),
  );
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  // Keep the picking target off TEXTURE0 and TEXTURE2, which hold the map and tile-slot lookup.
  gl.activeTexture(gl.TEXTURE3);
  const pickTexture = gl.createTexture();
  gl.bindTexture(gl.TEXTURE_2D, pickTexture);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, 1, 1, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  viewerState.pickFramebuffer = gl.createFramebuffer();
  gl.bindFramebuffer(gl.FRAMEBUFFER, viewerState.pickFramebuffer);
  gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, pickTexture, 0);
  if (gl.checkFramebufferStatus(gl.FRAMEBUFFER) !== gl.FRAMEBUFFER_COMPLETE)
    throw new Error('Не удалось подготовить выбор провинций');
  gl.bindFramebuffer(gl.FRAMEBUFFER, null);
  gl.activeTexture(gl.TEXTURE0);
  gl.bindTexture(gl.TEXTURE_2D_ARRAY, viewerState.texture);
  gl.disable(gl.DITHER); // Exact byte values for picking, including low province IDs.
  viewerState.colorsTexture = gl.createTexture();
  viewerState.occupationColorsTexture = gl.createTexture();
  viewerState.neutralMarkersTexture = gl.createTexture();
  viewerState.terrainTexture = gl.createTexture();
  viewerState.fogVisibilityTexture = gl.createTexture();
  viewerState.slot1Texture = gl.createTexture();
  viewerState.slot2Texture = gl.createTexture();
  viewerState.slot3Texture = gl.createTexture();
  viewerState.slotCountTexture = gl.createTexture();
  viewerState.slotBoundsTexture = gl.createTexture();
  updateLayerColors();
  updateTerrainTypes();
  updateNeutralFlags();
  updateFogVisibility();
}

export function updateFogVisibility() {
  if (!viewerState.fogVisibilityTexture) return;
  const maxId = Math.max(...viewerState.provinces.keys()),
    height = Math.ceil((maxId + 1) / 256),
    visibility = new Uint8Array(256 * height);
  if (!viewerState.mapMilitary?.fog_of_war) visibility.fill(255);
  else
    for (const id of viewerState.mapMilitary.visible_provinces || [])
      if (Number.isInteger(Number(id)) && Number(id) >= 0 && Number(id) <= maxId) visibility[Number(id)] = 255;
  gl.activeTexture(gl.TEXTURE7);
  gl.bindTexture(gl.TEXTURE_2D, viewerState.fogVisibilityTexture);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.R8, 256, height, 0, gl.RED, gl.UNSIGNED_BYTE, visibility);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  gl.activeTexture(gl.TEXTURE0);
}

export function updateTerrainTypes() {
  if (!viewerState.terrainTexture) return;
  const maxId = Math.max(...viewerState.provinces.keys()),
    height = Math.ceil((maxId + 1) / 256),
    terrain = new Uint8Array(256 * height);
  for (const p of viewerState.provinces.values())
    if (p.kind === 'land')
      terrain[p.id] = p.application_pending
        ? 3
        : {forest: 1, marsh: 2, ephemeral_wastes: 4}[p.landform ?? p.terrain_type] || 0;
  gl.activeTexture(gl.TEXTURE6);
  gl.bindTexture(gl.TEXTURE_2D, viewerState.terrainTexture);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.R8, 256, height, 0, gl.RED, gl.UNSIGNED_BYTE, terrain);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  gl.activeTexture(gl.TEXTURE0);
}

export function neutralMarkersInProvince(id) {
  return viewerState.mapMarkers.filter(
    marker => Number(marker.province_id) === Number(id) && (marker.state_id === null || marker.state_id === undefined),
  );
}

export function updateNeutralFlags() {
  if (!viewerState.neutralMarkersTexture || !viewerState.provinces.size) return;
  const maxId = Math.max(...viewerState.provinces.keys()),
    height = Math.ceil((maxId + 1) / 256),
    flags = new Uint8Array(256 * height * 4);
  const neutral = new Set();
  for (const marker of viewerState.mapMarkers) {
    if (marker.state_id !== null && marker.state_id !== undefined) continue;
    const province = viewerState.provinces.get(Number(marker.province_id));
    if (province?.kind === 'land') neutral.add(Number(province.id));
  }
  for (const id of neutral) flags.set([0, 0, 0, 255], id * 4);
  gl.activeTexture(gl.TEXTURE8);
  gl.bindTexture(gl.TEXTURE_2D, viewerState.neutralMarkersTexture);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, 256, height, 0, gl.RGBA, gl.UNSIGNED_BYTE, flags);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  gl.activeTexture(gl.TEXTURE0);
}

export function updateLayerColors() {
  if (!viewerState.colorsTexture) return;
  const maxId = Math.max(...viewerState.provinces.keys()),
    height = Math.ceil((maxId + 1) / 256),
    colors = new Uint8Array(256 * height * 4);
  const occupations = new Uint8Array(256 * height * 4);
  const slot1 = new Uint8Array(256 * height * 4),
    slot2 = new Uint8Array(256 * height * 4),
    slot3 = new Uint8Array(256 * height * 4);
  const slotCounts = new Uint8Array(256 * height),
    slotBounds = new Float32Array(256 * height * 4);
  const resourceColor = name => {
    const category = (viewerState.categoryList || []).find(item => item.layer === 'resources' && item.name === name);
    if (category && /^#[0-9a-f]{6}$/i.test(category.color))
      return category.color
        .slice(1)
        .match(/../g)
        .map(value => parseInt(value, 16));
    return [200, 190, 160];
  };
  const layer = viewerState.activeSettings.layer,
    categoryLayer = layer === 'military' ? 'states' : layer,
    fieldConfig = TERRAIN_FIELD_CONFIG[layer];
  gl.useProgram(viewerState.program);
  gl.uniform1i(viewerState.loc.ShowOccupation, layer === 'states' || layer === 'military' ? 1 : 0);
  gl.uniform1i(viewerState.loc.ShowNeutral, layer === 'states' || layer === 'military' ? 1 : 0);
  const numeric = p =>
    layer === 'population'
      ? p.kind === 'land' && p.population != null
        ? Number(p.population)
        : null
      : p.development == null
        ? null
        : Number(p.development);
  const numbers = ['population', 'development'].includes(layer)
    ? [...viewerState.provinces.values()].map(numeric).filter(v => v !== null)
    : [];
  const min = numbers.length ? Math.min(...numbers) : 0,
    max = numbers.length ? Math.max(...numbers) : 0;
  for (const p of viewerState.provinces.values()) {
    let rgb;
    const category = p.layers?.[categoryLayer];
    const fieldColor = fieldConfig
      ? fieldConfig.values.find(value => value.code === p[fieldConfig.field])?.color
      : null;
    if (viewerState.applicationSelectedIds.has(Number(p.id))) rgb = [238, 190, 82];
    else if (fieldConfig && fieldColor)
      rgb = fieldColor
        .slice(1)
        .match(/../g)
        .map(x => parseInt(x, 16));
    else if (!fieldConfig && category && /^#[0-9a-f]{6}$/i.test(category.color))
      rgb = category.color
        .slice(1)
        .match(/../g)
        .map(x => parseInt(x, 16));
    else if (!fieldConfig && numbers.length && numeric(p) !== null) {
      const t = max === min ? 0.5 : (numeric(p) - min) / (max - min);
      rgb = [Math.round(55 + 177 * t), Math.round(65 + 133 * t), Math.round(62 + 41 * t)];
    }
    if (rgb) colors.set([...rgb, 255], p.id * 4);
    const colony = viewerState.mapColonies.find(item => Number(item.province_id) === Number(p.id));
    if (colony?.color) {
      const colonyRgb = colony.color
        .slice(1)
        .match(/../g)
        .map(x => parseInt(x, 16));
      occupations.set([...colonyRgb, 128], p.id * 4);
    } else if (p.occupation_color) {
      const occupationRgb = p.occupation_color
        .slice(1)
        .match(/../g)
        .map(x => parseInt(x, 16));
      occupations.set([...occupationRgb, 255], p.id * 4);
    }
    if (layer === 'resources') {
      const slots = p.slots || [];
      slotCounts[p.id] = Math.min(3, slots.length);
      slots.slice(0, 3).forEach((name, index) => {
        const slotRgb = resourceColor(name);
        const target = index === 0 ? slot1 : index === 1 ? slot2 : slot3;
        target.set([...slotRgb, 255], p.id * 4);
      });
      const b = p.bbox || [0, 0, 1, 1];
      slotBounds.set([b[0], b[1], b[2] - b[0], b[3] - b[1]], p.id * 4);
    }
  }
  gl.activeTexture(gl.TEXTURE4);
  gl.bindTexture(gl.TEXTURE_2D, viewerState.colorsTexture);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, 256, height, 0, gl.RGBA, gl.UNSIGNED_BYTE, colors);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  gl.activeTexture(gl.TEXTURE5);
  gl.bindTexture(gl.TEXTURE_2D, viewerState.occupationColorsTexture);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, 256, height, 0, gl.RGBA, gl.UNSIGNED_BYTE, occupations);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  gl.activeTexture(gl.TEXTURE9);
  gl.bindTexture(gl.TEXTURE_2D, viewerState.slot1Texture);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, 256, height, 0, gl.RGBA, gl.UNSIGNED_BYTE, slot1);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  gl.activeTexture(gl.TEXTURE10);
  gl.bindTexture(gl.TEXTURE_2D, viewerState.slot2Texture);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, 256, height, 0, gl.RGBA, gl.UNSIGNED_BYTE, slot2);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  gl.activeTexture(gl.TEXTURE11);
  gl.bindTexture(gl.TEXTURE_2D, viewerState.slot3Texture);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, 256, height, 0, gl.RGBA, gl.UNSIGNED_BYTE, slot3);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  gl.activeTexture(gl.TEXTURE12);
  gl.bindTexture(gl.TEXTURE_2D, viewerState.slotCountTexture);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.R8, 256, height, 0, gl.RED, gl.UNSIGNED_BYTE, slotCounts);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  gl.activeTexture(gl.TEXTURE13);
  gl.bindTexture(gl.TEXTURE_2D, viewerState.slotBoundsTexture);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA32F, 256, height, 0, gl.RGBA, gl.FLOAT, slotBounds);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  gl.uniform1i(viewerState.loc.SplitResources, layer === 'resources' ? 1 : 0);
  gl.activeTexture(gl.TEXTURE0);
  updateNeutralFlags();
}

export function uniforms() {
  gl.useProgram(viewerState.program);
  gl.uniform2f(viewerState.loc.Viewport, canvas.width, canvas.height);
  gl.uniform2f(viewerState.loc.Offset, view.x, view.y);
  gl.uniform1f(viewerState.loc.Scale, view.scale);
  gl.uniform2f(
    viewerState.loc.Dpr,
    canvas.width / viewerState.viewportWidth,
    canvas.height / viewerState.viewportHeight,
  );
  gl.uniform1i(viewerState.loc.Selected, viewerState.selected);
  gl.uniform1i(
    viewerState.loc.FogEnabled,
    viewerState.activeSettings.layer === 'military' && !!viewerState.mapMilitary?.fog_of_war,
  );
  const routeHighlights = [...viewerState.tradeRouteIds, ...viewerState.colonizationRouteIds].slice(0, 50);
  gl.uniform1iv(
    viewerState.loc.RouteIds,
    Int32Array.from(Array.from({length: 50}, (_, i) => Number(routeHighlights[i]) || 0)),
  );
  gl.uniform1i(viewerState.loc.RouteCount, routeHighlights.length);
}

export function resetTileCache(nextSlots) {
  viewerState.cacheSlots = nextSlots;
  viewerState.tileCache.clear();
  viewerState.tileLoading.clear();
  viewerState.tileUse = 0;
  gl.activeTexture(gl.TEXTURE0);
  if (viewerState.texture) gl.deleteTexture(viewerState.texture);
  viewerState.texture = gl.createTexture();
  gl.bindTexture(gl.TEXTURE_2D_ARRAY, viewerState.texture);
  gl.texStorage3D(gl.TEXTURE_2D_ARRAY, 1, gl.RGBA8, viewerState.tileSize, viewerState.tileSize, viewerState.cacheSlots);
  gl.texParameteri(gl.TEXTURE_2D_ARRAY, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D_ARRAY, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  if (typeof gl.clearTexImage === 'function')
    gl.clearTexImage(gl.TEXTURE_2D_ARRAY, 0, gl.RGBA, gl.UNSIGNED_BYTE, new Uint8Array([0, 0, 0, 0]));
  gl.activeTexture(gl.TEXTURE2);
  gl.bindTexture(gl.TEXTURE_2D, viewerState.tileSlotsTexture);
  gl.texSubImage2D(
    gl.TEXTURE_2D,
    0,
    0,
    0,
    viewerState.columns,
    viewerState.rows,
    gl.RED,
    gl.UNSIGNED_BYTE,
    new Uint8Array(viewerState.columns * viewerState.rows),
  );
  gl.activeTexture(gl.TEXTURE0);
}

export function tileRange() {
  // Keep the cache sized to the actual viewport. A one-tile preload margin
  // can exceed the compact zoomed-in cache and evict tiles that are still
  // visible, producing rectangular gaps while the camera is moving.
  const worldLeft = -view.x / view.scale,
    worldTop = -view.y / view.scale;
  const worldRight = (viewerState.viewportWidth - view.x) / view.scale,
    worldBottom = (viewerState.viewportHeight - view.y) / view.scale;
  const left = Math.max(
      Math.floor(viewerState.region[0] / viewerState.tileSize),
      Math.floor(worldLeft / viewerState.tileSize),
    ),
    top = Math.max(
      Math.floor(viewerState.region[1] / viewerState.tileSize),
      Math.floor(worldTop / viewerState.tileSize),
    );
  const right = Math.min(
      Math.ceil(viewerState.region[2] / viewerState.tileSize) - 1,
      Math.ceil(worldRight / viewerState.tileSize) - 1,
    ),
    bottom = Math.min(
      Math.ceil(viewerState.region[3] / viewerState.tileSize) - 1,
      Math.ceil(worldBottom / viewerState.tileSize) - 1,
    );
  const result = [];
  for (let y = top; y <= bottom; y++) for (let x = left; x <= right; x++) result.push([x, y]);
  return result;
}

export function tileSlotFor(key, visible) {
  const current = viewerState.tileCache.get(key);
  if (current) {
    current.last = ++viewerState.tileUse;
    return current.slot;
  }
  let slot = -1;
  for (let i = 0; i < viewerState.cacheSlots; i++) {
    if (
      ![...viewerState.tileCache.values()].some(item => item.slot === i) &&
      ![...viewerState.tileLoading.values()].some(value => value === i)
    ) {
      slot = i;
      break;
    }
  }
  if (slot < 0) {
    const candidates = [...viewerState.tileCache.entries()]
      .filter(([k]) => !visible.has(k))
      .sort((a, b) => a[1].last - b[1].last);
    if (!candidates.length) return -1;
    const [oldKey, old] = candidates[0];
    viewerState.tileCache.delete(oldKey);
    clearTileSlot(oldKey, old.slot);
    slot = old.slot;
  }
  viewerState.tileCache.set(key, {slot, last: ++viewerState.tileUse});
  return slot;
}

export function clearTileSlot(key, slot) {
  const [x, y] = key.split(',').map(Number);
  gl.activeTexture(gl.TEXTURE2);
  gl.bindTexture(gl.TEXTURE_2D, viewerState.tileSlotsTexture);
  gl.texSubImage2D(gl.TEXTURE_2D, 0, x, y, 1, 1, gl.RED, gl.UNSIGNED_BYTE, new Uint8Array([0]));
  gl.activeTexture(gl.TEXTURE0);
}

export async function decodeTileSource(blob) {
  if (!tileSourceNeedsImage) {
    const bitmap = await createImageBitmap(blob, {premultiplyAlpha: 'none', colorSpaceConversion: 'none'});
    return {image: bitmap, width: bitmap.width, height: bitmap.height, release: () => bitmap.close()};
  }
  const url = URL.createObjectURL(blob);
  const image = new Image();
  image.src = url;
  try {
    if (image.decode) await image.decode();
    else
      await new Promise((resolve, reject) => {
        image.onload = resolve;
        image.onerror = reject;
      });
  } catch (error) {
    URL.revokeObjectURL(url);
    throw error;
  }
  return {image, width: image.naturalWidth, height: image.naturalHeight, release: () => URL.revokeObjectURL(url)};
}

export function releaseTileSource(source) {
  try {
    source.release();
  } catch {}
}

export async function loadTile(tx, ty, slot) {
  const key = `${tx},${ty}`;
  viewerState.tileLoading.set(key, slot);
  try {
    const response = await fetch(`map-data/tiles/${key.replace(',', '_')}.png?v=${viewerState.tileRevision}`);
    if (!response.ok) throw new Error(`Не найден тайл ${key}`);
    const source = await decodeTileSource(await response.blob());
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D_ARRAY, viewerState.texture);
    gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false);
    gl.texSubImage3D(
      gl.TEXTURE_2D_ARRAY,
      0,
      0,
      0,
      slot,
      source.width,
      source.height,
      1,
      gl.RGBA,
      gl.UNSIGNED_BYTE,
      source.image,
    );
    releaseTileSource(source);
    const current = viewerState.tileCache.get(key);
    if (current && current.slot === slot) {
      gl.activeTexture(gl.TEXTURE2);
      gl.bindTexture(gl.TEXTURE_2D, viewerState.tileSlotsTexture);
      gl.texSubImage2D(gl.TEXTURE_2D, 0, tx, ty, 1, 1, gl.RED, gl.UNSIGNED_BYTE, new Uint8Array([slot + 1]));
      gl.activeTexture(gl.TEXTURE0);
    }
  } catch (error) {
    console.warn(error);
  } finally {
    if (viewerState.tileLoading.get(key) === slot) viewerState.tileLoading.delete(key);
    for (const components of thematicComponents.values())
      for (const component of components) component.labelWaiting = false;
    schedule();
  }
}

export function ensureVisibleTiles() {
  const visible = new Set(tileRange().map(([x, y]) => `${x},${y}`));
  for (const key of visible) {
    const [tx, ty] = key.split(',').map(Number);
    const slot = tileSlotFor(key, visible);
    if (slot < 0 || viewerState.tileLoading.has(key)) continue;
    if (!viewerState.tileCache.get(key)?.loaded) {
      viewerState.tileCache.get(key).loaded = true;
      loadTile(tx, ty, slot);
    }
  }
}

export function updateTileCapacity() {
  const next = Math.min(viewerState.regionSlots, view.scale > view.min * 1.8 ? 12 : 25);
  if (next !== viewerState.cacheSlots) resetTileCache(next);
}
