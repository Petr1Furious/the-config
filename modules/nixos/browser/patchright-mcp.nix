{
  fetchurl,
  makeWrapper,
  nodejs,
  stdenvNoCC,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "patchright-mcp";
  # Some Playwright versions attach over CDP in a fresh empty context instead of
  # the profile's, so logins made in its window vanish. Check after bumping.
  version = "1.64.3";

  src = fetchurl {
    url = "https://registry.npmjs.org/patchright-core/-/patchright-core-${finalAttrs.version}.tgz";
    hash = "sha256-ON3SIqdXZPj4dkh+yOSkG305ClWy1fp1GOXKrVJ07gs=";
  };

  nativeBuildInputs = [ makeWrapper ];

  postPatch = ''
    cp ${./human-input.js} lib/human-input.js
    substituteInPlace lib/coreBundle.js \
      --replace-fail \
        'await locator3.click(options);' \
        'await require("./human-input.js").click(locator3, options, false);' \
      --replace-fail \
        'await locator3.dblclick(options);' \
        'await require("./human-input.js").click(locator3, options, true);' \
      --replace-fail \
        'await locator3.pressSequentially(secret.value, tab2.actionTimeoutOptions);' \
        'await require("./human-input.js").type(locator3, secret.value, tab2.actionTimeoutOptions);' \
      --replace-fail \
        'await locator3.fill(secret.value, tab2.actionTimeoutOptions);' \
        'await require("./human-input.js").type(locator3, secret.value, tab2.actionTimeoutOptions);'
  '';

  installPhase = ''
    mkdir -p $out/lib/node_modules/patchright-core
    cp -r . $out/lib/node_modules/patchright-core
    makeWrapper ${nodejs}/bin/node $out/bin/patchright-mcp \
      --add-flags "$out/lib/node_modules/patchright-core/cli.js mcp"
  '';

  meta.mainProgram = "patchright-mcp";
})
