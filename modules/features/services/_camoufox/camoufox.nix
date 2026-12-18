{
  lib,
  stdenv,
  fetchurl,
  unzip,
  autoPatchelfHook,
  patchelfUnstable,
  alsa-lib,
  dbus,
  ffmpeg,
  fontconfig,
  freetype,
  gtk3,
  libGL,
  libx11,
  libxcomposite,
  libxcursor,
  libxdamage,
  libxext,
  libxfixes,
  libxi,
  libxrandr,
  libxrender,
  libxtst,
  libpulseaudio,
  libva,
  libxcb,
  pciutils,
  pipewire,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "camoufox";
  version = "158.0.1";
  release = "beta.41";

  src = fetchurl {
    url = "https://github.com/daijro/camoufox/releases/download/v${finalAttrs.version}-${finalAttrs.release}/camoufox-${finalAttrs.version}-${finalAttrs.release}-lin.x86_64.zip";
    hash = "sha256-Py6x0EUfpY5F5D5V9eYYFWUGl5GuYMBXTwzrHwE0HDM=";
  };

  unpackCmd = "mkdir src && unzip -qq $curSrc -d src";

  nativeBuildInputs = [
    unzip
    autoPatchelfHook
    patchelfUnstable
  ];

  buildInputs = [
    alsa-lib
    dbus
    fontconfig
    freetype
    gtk3
    libx11
    libxcomposite
    libxcursor
    libxdamage
    libxext
    libxfixes
    libxi
    libxrandr
    libxrender
    libxtst
    libxcb
    stdenv.cc.cc.lib
  ];

  # Firefox loads these with dlopen, so they are not in DT_NEEDED.
  runtimeDependencies = [
    ffmpeg.lib
    libGL
    libpulseaudio
    libva.out
    pciutils
  ];

  appendRunpaths = [ "${pipewire}/lib" ];

  # Firefox applies its own relocations from fixed offsets, as in nixpkgs firefox-bin.
  patchelfFlags = [ "--no-clobber-old-sections" ];

  installPhase = ''
    runHook preInstall
    mkdir -p $out/lib/camoufox $out/bin
    cp -r . $out/lib/camoufox/
    # camoufox-js reads version.json to accept an install directory.
    printf '{"version":"%s","release":"%s"}' ${finalAttrs.version} ${finalAttrs.release} \
      > $out/lib/camoufox/version.json
    ln -s $out/lib/camoufox/camoufox-bin $out/bin/camoufox
    runHook postInstall
  '';

  meta = {
    description = "Firefox build with fingerprint spoofing for automation";
    homepage = "https://github.com/daijro/camoufox";
    license = lib.licenses.mpl20;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "camoufox";
  };
})
