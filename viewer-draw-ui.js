// Оркестратор кадра: один requestAnimationFrame-проход.
import {canvas, gl, view, viewerState} from './viewer-core.js?v=neutral-battles-20261221b';
import {ensureVisibleTiles, uniforms, updateTileCapacity} from './viewer-gl-ui.js?v=neutral-battles-20261221b';
import {updateScale} from './viewer-input-ui.js?v=neutral-battles-20261221b';
import {drawLabels} from './viewer-labels-ui.js?v=neutral-battles-20261221b';
import {drawMeasurements} from './viewer-overlays-ui.js?v=neutral-battles-20261221b';

export function draw() {
  viewerState.frame = 0;
  if (!viewerState.ready) return;
  updateTileCapacity();
  ensureVisibleTiles();
  gl.bindFramebuffer(gl.FRAMEBUFFER, null);
  gl.viewport(0, 0, canvas.width, canvas.height);
  uniforms();
  gl.uniform1i(viewerState.loc.Pick, 0);
  gl.drawArrays(gl.TRIANGLES, 0, 3);
  drawLabels();
  drawMeasurements();
  updateScale();
  if (viewerState.selectedMarkerPopup) {
    const x = viewerState.selectedMarkerPopup.x * view.scale + view.x,
      y = viewerState.selectedMarkerPopup.y * view.scale + view.y;
    window.dispatchEvent(
      new CustomEvent('map:marker-position', {
        detail: {
          id: viewerState.selectedMarkerPopup.id,
          x,
          y,
          visible: x >= 0 && x <= viewerState.viewportWidth && y >= 0 && y <= viewerState.viewportHeight,
        },
      }),
    );
  }
}
