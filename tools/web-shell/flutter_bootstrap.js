{{flutter_js}}
{{flutter_build_config}}
for (const build of _flutter.buildConfig.builds) {
  if (build.mainJsPath) build.mainJsPath += '?v=passkey7-20261031';
}
_flutter.loader.load({config: {canvasKitMaximumSurfaces: 2}, onEntrypointLoaded: async initializer => {
 const boot = document.getElementById('boot-status');
 if (boot) boot.textContent = 'QYNX · Starting the secure app…';
 const engine = await initializer.initializeEngine({canvasKitMaximumSurfaces: 2});
 if (boot) boot.textContent = 'QYNX · Restoring your session…';
 await engine.runApp();
}}).catch(error => window.qynxBootError?.(error));
