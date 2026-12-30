{
  lib,
  wineWow64Packages,
  fetchFromGitHub,
  fetchpatch,
  fetchurl,
  fetchzip,
  autoconf,
  automake,
  desktop-file-utils,
  libgcrypt,
  perl,
  python3,
  samba,
  shared-mime-info,
  util-linux,
  tag,
  hash,
  geckoVersion,
  geckoHash32,
  geckoHash64,
  monoVersion,
  monoHash,
  xaliaVersion,
  xaliaHash,
}:
let
  version = lib.replaceStrings [ "-" ] [ "." ] (
    lib.removeSuffix "-wine" (lib.removePrefix "cachyos-" tag)
  );
  major = lib.head (builtins.match "cachyos-([0-9]+)\\..*" tag);

  geckoMsi =
    arch: geckoHash:
    fetchurl {
      url = "https://dl.winehq.org/wine/wine-gecko/${geckoVersion}/wine-gecko-${geckoVersion}-${arch}.msi";
      hash = geckoHash;
    };

  monoMsi = fetchurl {
    url = "https://dl.winehq.org/wine/wine-mono/${monoVersion}/wine-mono-${monoVersion}-x86.msi";
    hash = monoHash;
  };

  xalia = fetchzip {
    url = "https://github.com/madewokherd/xalia/releases/download/xalia-${xaliaVersion}/xalia-${xaliaVersion}-net48-mono.zip";
    hash = xaliaHash;
    stripRoot = false;
  };

  optimizeFlags = "-O2 -march=nocona -mtune=core-avx2 -mfpmath=sse -pipe -mno-avx -mno-avx2 -mno-avx512f -fvect-cost-model=cheap -fipa-pta";
  sanityFlags = "-fwrapv -fno-strict-aliasing -D_TIME_BITS=64 -D_FILE_OFFSET_BITS=64";
  debugFlags = "-ffunction-sections -fdata-sections -fno-omit-frame-pointer";
  warningFlags = "-Wno-incompatible-pointer-types";
  commonFlags = "${optimizeFlags} ${sanityFlags} ${debugFlags} ${warningFlags}";

  startsByName = lib.makeBinPath [
    desktop-file-utils
    samba
    shared-mime-info
  ];
  setsTheLoader = "--set WINELOADER \"$hidden\"";
  wrapsWine =
    postInstall:
    assert lib.assertMsg (lib.hasInfix setsTheLoader postInstall)
      "nixpkgs no longer wraps Wine with ${setsTheLoader}, so package.nix has to add its PATH in another way";
    lib.replaceStrings [ setsTheLoader ] [ "${setsTheLoader} --suffix PATH : ${startsByName}" ]
      postInstall;

  # Wine before 10 uses `bool` as an identifier; C23 reserves it as a keyword.
  legacyCStd = lib.optionalString (lib.versionOlder major "10") " -std=gnu17";
in
(wineWow64Packages.stableFull.override { embedInstallers = false; }).overrideAttrs (old: {
  pname = "wine-cachyos";
  inherit version;

  src = fetchFromGitHub {
    owner = "CachyOS";
    repo = "wine-cachyos";
    rev = tag;
    inherit hash;
  };

  # why: nixpkgs' cert-path.patch fits no CachyOS tree, this one fits from Wine 10 on, and Wine 11.1 has the change
  patches =
    lib.optional (lib.versionAtLeast version "10" && lib.versionOlder version "11.1")
      (fetchpatch {
        name = "add-dll-accept-device-paths";
        url = "https://gitlab.winehq.org/wine/wine/-/commit/401910ae25a11032f2da7baa1666d71e8bca2496.patch";
        hash = "sha256-2726u9/vhhx39Tq7vOw24hslmeyZZEbxRRqe7JMFvCU=";
      });

  nativeBuildInputs = old.nativeBuildInputs ++ [
    autoconf
    automake
    perl
    python3
    util-linux
  ];

  buildInputs = old.buildInputs ++ [ libgcrypt ];

  postPatch = ''
    export HOME="$TMPDIR"
    patchShebangs tools dlls/winevulkan/make_vulkan autogen.sh
    ./autogen.sh
  '';

  # why: configure leaves a part out with a printed notice when its library is absent, and fails only for a part asked for by name
  configureFlags =
    old.configureFlags
    ++ map (part: "--with-${part}") [
      "alsa"
      "cups"
      "dbus"
      "ffmpeg"
      "fontconfig"
      "freetype"
      "gcrypt"
      "gettext"
      "gnutls"
      "gphoto"
      "gssapi"
      "gstreamer"
      "inotify"
      "krb5"
      "mingw"
      "netapi"
      "opencl"
      "opengl"
      "pcap"
      "pulse"
      "sane"
      "sdl"
      "udev"
      "unwind"
      "usb"
      "v4l2"
      "x"
      "xcomposite"
      "xcursor"
      "xfixes"
      "xinerama"
      "xinput"
      "xinput2"
      "xrandr"
      "xrender"
      "xshape"
      "xshm"
      "xxf86vm"
    ]
    ++ map (part: "--without-${part}") [
      "capi"
      "osmesa"
      "oss"
      "piper"
      "vosk"
    ]
    ++ [
      "--disable-lsteamclient"
      "--disable-tests"
      "--enable-build-id"
    ];

  env = old.env // {
    CFLAGS = "${commonFlags} -mcmodel=small${legacyCStd}";
    CXXFLAGS = "${commonFlags} -mcmodel=small -std=c++17";
    CROSSCFLAGS = "${commonFlags} -s${legacyCStd}";
    CROSSCXXFLAGS = "${commonFlags} -s -std=c++17";
    CROSSLDFLAGS = "-Wl,-O1,--sort-common,--as-needed -Wl,--file-alignment,4096";
  };

  postInstall = wrapsWine old.postInstall + ''
    install -d "$out/share/wine/gecko" "$out/share/wine/mono" "$out/share/xalia"
    ln -s ${geckoMsi "x86" geckoHash32} "$out/share/wine/gecko/wine-gecko-${geckoVersion}-x86.msi"
    ln -s ${geckoMsi "x86_64" geckoHash64} "$out/share/wine/gecko/wine-gecko-${geckoVersion}-x86_64.msi"
    ln -s ${monoMsi} "$out/share/wine/mono/wine-mono-${monoVersion}-x86.msi"
    cp -r ${xalia}/. "$out/share/xalia/"
  '';

  passthru = (old.passthru or { }) // {
    updateScript = null;
    inherit
      tag
      major
      geckoVersion
      monoVersion
      xaliaVersion
      ;
  };

  meta = old.meta // {
    description = "Wine with CachyOS and Proton patches, new WoW64 (x86_64 + i386)";
    homepage = "https://github.com/CachyOS/wine-cachyos";
    platforms = [ "x86_64-linux" ];
    badPlatforms = [ ];
    maintainers = [ ];
    inherit version;
  };
})
