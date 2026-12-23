unit Vulkan_Components_Light;

interface

{$INCLUDE VulkanPackage.inc}

uses
  System.Math, System.SysUtils,
  PasVulkan.Math.Double;

type
  // KHR_lights_punctual's three punctual light types.  ltNone marks a light
  // whose "type" the source file left unrecognised - kept in case its
  // position/direction are still useful, but no type-specific lighting
  // applies to it.
  TvgLightType = (ltNone, ltDirectional, ltPoint, ltSpot);
  TvgLightingMode = (vlmUnlit, vlmHeadlight, vlmSceneLights);

  { TvgLight

    One glTF KHR_lights_punctual light, already resolved to world space at
    load time: Position/Direction come from the node that referenced it, via
    that node's world transform - a light is otherwise just data here, not
    tied to any node.  Field names, defaults and units follow the extension
    spec directly:

      Intensity            - lux for Directional, candela for Point/Spot
      Range                - metres; 0 means infinite (the spec's default
                              when the field is absent)
      InnerConeAngle,
      OuterConeAngle       - radians; Spot only

    CastShadows is this engine's, not the extension's: a renderer with
    Shadows on draws a shadow map from the first directional light that has
    it set (see TvgRenderEngine.Shadows).  Other light types do not cast
    yet. }
  TvgLight = record
    // Assigned by the scene when an object-set load takes ownership.
    // Identity survives placement and does not depend on editable values.
    Identity       : UInt64;
    Name           : String;
    LightType      : TvgLightType;
    Color          : TpvVector3D;   // linear RGB, default (1,1,1)
    Intensity      : Double;        // default 1
    Range          : Double;        // default 0 (infinite)
    InnerConeAngle : Double;        // default 0, Spot only
    OuterConeAngle : Double;        // default Pi/4, Spot only
    Position       : TpvVector3D;   // world space; Point/Spot
    Direction      : TpvVector3D;   // world space, normalised, the node's local -Z axis; Directional/Spot
    CastShadows    : Boolean;       // default False; Directional only, for now
  end;

  { TvgLightGPUData

    TvgLight narrowed and packed for the lights storage buffer: std430
    layout, vec4-aligned, single precision, four plain vec4s with no
    trailing padding needed since 4 singles already fill 16 bytes.  Position
    is relative to TvgScene.WorldOrigin, exactly like vertex data - see
    TvgLightToGPUData, which does that subtraction - not survey coordinates.

    Field packing (must stay in step with the GLSL struct
    TvgDescriptorArray_SB_Light.GetShaderDescriptorStringTemplate_Vertex
    declares ahead of the lights buffer block):
      PositionRange.xyz  = local-space position (Point/Spot)
      PositionRange.w    = range, 0 = infinite
      DirectionType.xyz  = local-space direction, normalised (Directional/Spot)
      DirectionType.w    = TvgLightType as a float (Ord: 0=None,1=Directional,2=Point,3=Spot)
      ColorIntensity.rgb = linear colour
      ColorIntensity.w   = intensity
      ConeAngles.x       = cos(InnerConeAngle)
      ConeAngles.y       = cos(OuterConeAngle)
      ConeAngles.z       = 1 for the light the shadow map is drawn from,
                           set by the scene (TvgLightToGPUData leaves 0)
      ConeAngles.w       = unused }
  TvgLightGPUData = packed record
    PositionRange  : array[0..3] of Single;
    DirectionType  : array[0..3] of Single;
    ColorIntensity : array[0..3] of Single;
    ConeAngles     : array[0..3] of Single;
  end;

  // aWorldOrigin is TvgScene.WorldOrigin: narrowing aLight.Position to
  // Single without subtracting it first would round a real-world position
  // the same way an un-offset vertex would - see VG_LOCAL_COORD_LIMIT.
  function TvgLightToGPUData(const aLight: TvgLight; const aWorldOrigin: TpvVector3D): TvgLightGPUData;

  // Shared with the prebuilt shaders; embedded at compile time, no GLSL
  // source files are needed by deployed applications using generated shaders.
  function vgLightingGLSL(const aLightArray: String): String;
  function vgLightingVertexGLSL: String;

  { vgShadowFactor (VulkanShaders/ShadowFactor.glsl) for a generated
    fragment shader: aShadowData is the GLSL expression of the shadow UBO's
    mat4[2] (the renderer's ShadowMatrix descriptor, binding 3) and aShadowMap
    the name of its sampler2DShadow (ShadowMap, binding 4).  Define
    VG_SHADOWS and put this ahead of vgLightingGLSL for Lighting.glsl to
    darken the shadow light by it. }
  function vgShadowFactorGLSL(const aShadowData, aShadowMap: String): String;

  { A directional light: white, shining along aDirection (normalised here).
    Add it to TvgScene.Lights. }
  function vgDirectionalLight(const aDirection: TpvVector3D; aIntensity: Double = 1;
                              aCastShadows: Boolean = True): TvgLight;

  { The light view-projection a shadow map is drawn with: an orthographic
    box looking along aDirection that holds the sphere around aBoundsMin..
    aBoundsMax, to Vulkan clip space (depth 0..1, near 0).  For the shader
    as clip := M * vec4(position, 1), the same convention (and operand
    order, View * Projection) as TvgCamera.  Pass bounds relative to
    TvgScene.WorldOrigin, as vertex data is.  Identity for a zero direction. }
  function vgShadowLightMatrix(const aDirection, aBoundsMin, aBoundsMax: TpvVector3D): TpvMatrix4x4D;

  { clip := M * vec4(aPoint, 1), as the shader computes it (column-major). }
  function vgTransformPoint(const aMatrix: TpvMatrix4x4D; const aPoint: TpvVector3D): TpvVector4D;

implementation

const
  FragmentSource =
    {$I Lighting.inc}
  VertexSource =
    {$I LightingVertex.inc}
  ShadowFactorSource =
    {$I ShadowFactor.inc}

function vgLightingGLSL(const aLightArray: String): String;
begin
  Result := StringReplace(FragmentSource, 'VG_LIGHTS', aLightArray, [rfReplaceAll]);
end;

function vgLightingVertexGLSL: String;
begin
  Result := VertexSource;
end;

function vgShadowFactorGLSL(const aShadowData, aShadowMap: String): String;
begin
  Result := StringReplace(ShadowFactorSource, 'VG_SHADOW_DATA', aShadowData, [rfReplaceAll]);
  Result := StringReplace(Result, 'VG_SHADOW_MAP', aShadowMap, [rfReplaceAll]);
end;

function vgDirectionalLight(const aDirection: TpvVector3D; aIntensity: Double;
                            aCastShadows: Boolean): TvgLight;
begin
  Result                := Default(TvgLight);
  Result.Name           := 'Directional';
  Result.LightType      := ltDirectional;
  Result.Color          := TpvVector3D.Create(1, 1, 1);
  Result.Intensity      := aIntensity;
  Result.OuterConeAngle := Pi / 4;
  if aDirection.Length > 0 then
    Result.Direction    := aDirection.Normalize
  else
    Result.Direction    := TpvVector3D.Create(0, 0, -1);
  Result.CastShadows    := aCastShadows;
end;

function vgShadowLightMatrix(const aDirection, aBoundsMin, aBoundsMax: TpvVector3D): TpvMatrix4x4D;
var
  Dir, Up, Center, Eye : TpvVector3D;
  XAxis, YAxis, ZAxis  : TpvVector3D;
  Radius, NearP, FarP  : Double;
  InvDepth             : Double;
  View, Proj           : TpvMatrix4x4D;
begin
  Result := TpvMatrix4x4D.Create(1, 0, 0, 0,  0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1);
  if aDirection.Length <= 0 then
    Exit;
  Dir    := aDirection.Normalize;
  Center := (aBoundsMin + aBoundsMax) * 0.5;
  Radius := (aBoundsMax - aBoundsMin).Length * 0.5;
  if not (Radius > 1e-6) then
    Radius := 1e-6;

  // The eye two radii back along the light, so the whole sphere lies from
  // one radius to three in front of it; a little margin either side.
  Eye   := Center - Dir * (2 * Radius);
  NearP := Radius * 0.99;
  FarP  := Radius * 3.01;

  // Any up that is not along the light.
  if Abs(Dir.z) < 0.9 then
    Up := TpvVector3D.Create(0, 0, 1)
  else
    Up := TpvVector3D.Create(0, 1, 0);

  // As TvgCamera.RecalculateViewMatrix (right-handed, looking down -Z).
  ZAxis := (Dir * -1).Normalize;
  XAxis := Up.Cross(ZAxis).Normalize;
  YAxis := ZAxis.Cross(XAxis).Normalize;
  View.Columns[0] := TpvVector4D.Create(XAxis.x, YAxis.x, ZAxis.x, 0);
  View.Columns[1] := TpvVector4D.Create(XAxis.y, YAxis.y, ZAxis.y, 0);
  View.Columns[2] := TpvVector4D.Create(XAxis.z, YAxis.z, ZAxis.z, 0);
  View.Columns[3] := TpvVector4D.Create(-XAxis.Dot(Eye), -YAxis.Dot(Eye), -ZAxis.Dot(Eye), 1);

  // As TvgCamera's orthographic projection, left/bottom -Radius and
  // right/top +Radius: depth (z + near) / (near - far), 0 at near, 1 at far.
  InvDepth := 1.0 / (NearP - FarP);
  Proj := TpvMatrix4x4D.Create(
    1 / Radius, 0, 0, 0,
    0, 1 / Radius, 0, 0,
    0, 0, InvDepth, 0,
    0, 0, NearP * InvDepth, 1);

  Result := View * Proj;
end;

function vgTransformPoint(const aMatrix: TpvMatrix4x4D; const aPoint: TpvVector3D): TpvVector4D;
var
  R : Integer;
  V : array[0..3] of Double;
begin
  for R := 0 to 3 do
    V[R] := aMatrix.RawComponents[0, R] * aPoint.x +
            aMatrix.RawComponents[1, R] * aPoint.y +
            aMatrix.RawComponents[2, R] * aPoint.z +
            aMatrix.RawComponents[3, R];
  Result := TpvVector4D.Create(V[0], V[1], V[2], V[3]);
end;

function TvgLightToGPUData(const aLight: TvgLight; const aWorldOrigin: TpvVector3D): TvgLightGPUData;
var
  LocalPos : TpvVector3D;
begin
  LocalPos := aLight.Position - aWorldOrigin;

  Result.PositionRange[0] := LocalPos.x;
  Result.PositionRange[1] := LocalPos.y;
  Result.PositionRange[2] := LocalPos.z;
  Result.PositionRange[3] := aLight.Range;

  Result.DirectionType[0] := aLight.Direction.x;
  Result.DirectionType[1] := aLight.Direction.y;
  Result.DirectionType[2] := aLight.Direction.z;
  Result.DirectionType[3] := Ord(aLight.LightType);

  Result.ColorIntensity[0] := aLight.Color.x;
  Result.ColorIntensity[1] := aLight.Color.y;
  Result.ColorIntensity[2] := aLight.Color.z;
  Result.ColorIntensity[3] := aLight.Intensity;

  Result.ConeAngles[0] := Cos(aLight.InnerConeAngle);
  Result.ConeAngles[1] := Cos(aLight.OuterConeAngle);
  Result.ConeAngles[2] := 0.0;
  Result.ConeAngles[3] := 0.0;
end;

end.
