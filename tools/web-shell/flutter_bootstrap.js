{{flutter_js}}
{{flutter_build_config}}

for (const build of _flutter.buildConfig.builds) {
  if (build.mainJsPath) build.mainJsPath = 'qynx-builds/__QYNX_RELEASE__/' + build.mainJsPath + '?v=__QYNX_RELEASE__';
}
const medfluxWebConfig = {canvasKitMaximumSurfaces: 2, canvasKitBaseUrl: '/canvaskit/', assetBase:'qynx-builds/__QYNX_RELEASE__/'};
_flutter.loader.load({config: medfluxWebConfig, onEntrypointLoaded: async initializer => {
 const boot = document.getElementById('boot-status');
 if (boot) boot.textContent = 'MedFlux · Starting the secure app…';
 const engine = await initializer.initializeEngine(medfluxWebConfig);
 if (boot) boot.textContent = 'MedFlux · Restoring your session…';
 await engine.runApp();
}}).catch(error => window.qynxBootError?.(error));
