{ stdenvNoCC, fetchurl }:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "t3code";
  version = "0.1.13";

  src = fetchurl {
    url = "https://github.com/pingdotgg/t3code/releases/download/v${finalAttrs.version}/t3-${finalAttrs.version}-linux-x64.tar.gz";
    hash = "sha256-ZOD4RG0/YYsVfU5aCmgIqzyL8aGz5E6rMQDlVL4F5dc=";
  };

  dontFixup = true;

  installPhase = ''
    mkdir -p $out/bin
    cp -r . $out/libexec
    ln -s $out/libexec/t3 $out/bin/t3
  '';

  meta = {
    mainProgram = "t3";
    platforms = [ "x86_64-linux" ];
  };
})
