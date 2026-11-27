// Seat map editor: Konva stage over the venue's base PNG. Geometry editing
// (drag / marquee multi-select / group move / Cmd-click add / delete), zone painting,
// seat features and blocks, wheel-zoom + space-drag pan, single-level undo,
// explicit batch Save. Seats are filled with their zone colour (always, not
// only on maps presented as zoned) and a zone key under the toolbar reads it.

import Konva from 'konva'
import { loadEditorData, saveSeats } from './api'
import * as SeatStore from './seats'
import { withAlpha, zoneColor, zoneProgression } from './zone_colors'
import { initZoneKey } from './zone_key'
import { initSelection } from './selection'
import { initZonePanel } from './zone_panel'
import { initFeaturePanel } from './feature_panel'
import { initBlockPanel } from './block_panel'
import { createDecorations, removeDecoration, syncDecoration } from './seat_decorations'
import { initRadiusPanel } from './radius_panel'
import { initCoordinatePanels } from './coordinate_panel'
import { initLabelPanel } from './label_panel'
import { initRowPanel } from './row_panel'
import { initNumberPanel } from './number_panel'
import { initAddSeat } from './add_seat'

const MIN_ZOOM = 0.5
const MAX_ZOOM = 4
const ZOOM_STEP = 1.08

// Seat look (see seatStyle). FILL_ALPHA is close to the zoned sales map's
// fill-opacity (.8 in _seat_map.scss).
const FILL_ALPHA = 0.8
const SELECTED_FILL_ALPHA = 1
const OUTLINE_COLOR = '#111'
const OUTLINE_WIDTH = 1
const SELECTED_OUTLINE_WIDTH = 4
const HALO_COLOR = 'white'
const HALO_BLUR = 6

export async function boot(root) {
  const config = root.dataset
  const data = await loadEditorData(config.editorDataUrl)

  const container = document.getElementById('seatmap-editor')
  const mapWidth = data.seat_map.width || 1200
  const mapHeight = data.seat_map.height || 900

  const stage = new Konva.Stage({
    container: 'seatmap-editor',
    width: container.clientWidth,
    height: Math.max(480, window.innerHeight - container.getBoundingClientRect().top - 24)
  })
  const imageLayer = new Konva.Layer({ listening: true })
  const seatLayer = new Konva.Layer()
  const decorationLayer = new Konva.Layer({ listening: false }) // feature glyphs, block codes
  const overlayLayer = new Konva.Layer({ listening: false })
  stage.add(imageLayer, seatLayer, decorationLayer, overlayLayer)

  // Fit the map into the viewport; zoom multiplies this base scale.
  const baseScale = Math.min(stage.width() / mapWidth, stage.height() / mapHeight)
  let zoom = 1
  stage.scale({ x: baseScale, y: baseScale })

  const ctx = {
    stage,
    imageLayer,
    seatLayer,
    overlayLayer,
    store: SeatStore.createStore(data.seats),
    nodes: new Map(),
    decorations: createDecorations(decorationLayer),
    selection: new Set(),
    onSelectionChanged: [],
    pendingEdits: [], // per toolbar box: commits a typed, not-yet-applied value
    spacePanning: false,
    onSeatNode: null, // provided by initSelection
    addSeatOnClick: null, // provided by initAddSeat
    currentScale: () => baseScale * zoom,
    setStatus,
    onMutated: refreshDirtyState,
    onFieldEdited
  }
  const zoneKey = initZoneKey(document.getElementById('zone-key'))

  // --- UI elements ----------------------------------------------------------
  const ui = {
    deleteBtn: document.getElementById('delete-seats-btn'),
    undoBtn: document.getElementById('undo-btn'),
    saveBtn: document.getElementById('save-btn'),
    rowInput: document.getElementById('row-input'),
    numberInput: document.getElementById('number-input'),
    labelInput: document.getElementById('label-input'),
    zoneInput: document.getElementById('zone-input'),
    featureInput: document.getElementById('feature-input'),
    blockInput: document.getElementById('block-input'),
    radiusInput: document.getElementById('radius-input'),
    xInput: document.getElementById('x-input'),
    yInput: document.getElementById('y-input'),
    status: document.getElementById('editor-status')
  }

  function setStatus(message, kind = 'info') {
    ui.status.textContent = message || ''
    ui.status.className = kind === 'error' ? 'editor-status error' : 'editor-status'
  }

  // --- Base image -----------------------------------------------------------
  if (data.seat_map.image_url) {
    const img = new window.Image()
    img.onload = () => {
      imageLayer.add(new Konva.Image({ image: img, width: mapWidth, height: mapHeight }))
      imageLayer.batchDraw()
    }
    img.src = data.seat_map.image_url
  }

  // --- Seat rendering -------------------------------------------------------
  // Every seat is filled with its zone's colour, whether or not the map is
  // presented as zoned (zones price seats either way). The outline is neutral;
  // a selected seat keeps its zone fill (opaque) and gets a thick dark ring
  // with a white glow, which stands out on every palette colour and on the
  // base image. Seats with sold or held tickets carry a lock badge on the
  // decoration layer.
  function seatStyle(node, seat, selected) {
    const color = zoneColor(seat.zone, ctx.zoneProgression)
    node.setAttrs({
      fill: withAlpha(color, selected ? SELECTED_FILL_ALPHA : FILL_ALPHA),
      stroke: OUTLINE_COLOR,
      strokeWidth: selected ? SELECTED_OUTLINE_WIDTH : OUTLINE_WIDTH,
      shadowEnabled: selected,
      shadowColor: HALO_COLOR,
      shadowBlur: HALO_BLUR,
      shadowOpacity: 1
    })
  }

  function render() {
    // Per-map color progression, recomputed so newly stamped zones color up
    // immediately (matches ZoneHelper's per-map assignment).
    ctx.zoneProgression = zoneProgression(ctx.store.seats)

    // Remove nodes for seats gone from the store (deleted or undone adds).
    Array.from(ctx.nodes.keys()).forEach((key) => {
      if (!ctx.store.seats.has(key)) {
        removeDecoration(ctx.decorations, key)
        ctx.nodes.get(key).destroy()
        ctx.nodes.delete(key)
        ctx.selection.delete(key)
      }
    })

    ctx.store.seats.forEach((seat, key) => {
      let node = ctx.nodes.get(key)
      if (!node) {
        node = new Konva.Circle({ draggable: true })
        ctx.nodes.set(key, node)
        seatLayer.add(node)
        ctx.onSeatNode(node, key)
      }
      node.setAttrs({ x: seat.origin_x, y: seat.origin_y, radius: seat.width || SeatStore.DEFAULT_RADIUS })
      seatStyle(node, seat, ctx.selection.has(key))
      syncDecoration(ctx.decorations, key, seat, node)
    })
    seatLayer.batchDraw()
    decorationLayer.batchDraw()
    zoneKey.update(ctx.store.seats, ctx.zoneProgression)
    notifySelectionChanged()
  }

  function notifySelectionChanged() {
    ctx.onSelectionChanged.forEach((fn) => fn())
    ui.deleteBtn.disabled = ctx.selection.size === 0
  }

  // A toolbar box with a typed, unapplied value commits it to the seats it was
  // showing before the selection moves on. Normally its blur has already done
  // so (focus leaves the box on mousedown, before the canvas click selects);
  // this makes the order explicit. The commit's re-render runs here, under the
  // old selection, never nested inside the new selection's refresh.
  function flushPendingEdits() {
    ctx.pendingEdits.forEach((flush) => flush())
  }

  ctx.flushPendingEdits = flushPendingEdits

  ctx.setSelection = (keys, { additive = false } = {}) => {
    flushPendingEdits()
    if (!additive) ctx.selection.clear()
    keys.forEach((k) => ctx.selection.add(k))
    ctx.zoneProgression = zoneProgression(ctx.store.seats)
    ctx.store.seats.forEach((seat, key) => {
      const node = ctx.nodes.get(key)
      if (node) seatStyle(node, seat, ctx.selection.has(key))
    })
    seatLayer.batchDraw()
    notifySelectionChanged()
  }

  ctx.toggleSelected = (key) => {
    flushPendingEdits()
    if (ctx.selection.has(key)) ctx.selection.delete(key)
    else ctx.selection.add(key)
    ctx.setSelection(Array.from(ctx.selection))
  }

  function updateButtons() {
    const dirty = SeatStore.isDirty(ctx.store)
    ui.saveBtn.disabled = !dirty
    ui.undoBtn.disabled = !SeatStore.canUndo(ctx.store)
    document.getElementById('dirty-indicator').style.display = dirty ? 'inline' : 'none'
  }

  function refreshDirtyState() {
    updateButtons()
    render()
  }

  // A toolbar box holding a typed value keeps Save enabled, so a click on Save
  // reaches it: the box's blur applies the value before the click handler runs.
  function onFieldEdited(isPending) {
    if (isPending) ui.saveBtn.disabled = false
    else updateButtons()
  }

  // --- Zoom & pan -----------------------------------------------------------
  stage.on('wheel', (e) => {
    e.evt.preventDefault()
    const pointer = stage.getPointerPosition()
    const oldScale = ctx.currentScale()
    zoom = Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, zoom * (e.evt.deltaY < 0 ? ZOOM_STEP : 1 / ZOOM_STEP)))
    const newScale = ctx.currentScale()

    const mapPoint = {
      x: (pointer.x - stage.x()) / oldScale,
      y: (pointer.y - stage.y()) / oldScale
    }
    stage.scale({ x: newScale, y: newScale })
    stage.position({ x: pointer.x - mapPoint.x * newScale, y: pointer.y - mapPoint.y * newScale })
    stage.batchDraw()
  })

  window.addEventListener('keydown', (e) => {
    if (e.code === 'Space' && !isTyping(e)) {
      e.preventDefault()
      ctx.spacePanning = true
      stage.draggable(true)
      container.style.cursor = 'grab'
    }
  })
  window.addEventListener('keyup', (e) => {
    if (e.code === 'Space') {
      ctx.spacePanning = false
      stage.draggable(false)
      container.style.cursor = ''
    }
  })

  function isTyping(e) {
    return ['INPUT', 'TEXTAREA', 'SELECT'].includes(e.target.tagName)
  }

  // --- Delete ---------------------------------------------------------------
  function deleteSelection() {
    if (ctx.selection.size === 0) return
    const result = SeatStore.deleteSeats(ctx.store, Array.from(ctx.selection))
    if (result.blocked.length) {
      const locations = result.blocked.map((s) => s.location).join(', ')
      setStatus(`Cannot delete seats with sold or held tickets: ${locations}`, 'error')
      return
    }
    setStatus('Seat(s) deleted (not saved yet)')
    refreshDirtyState()
  }

  ui.deleteBtn.addEventListener('click', deleteSelection)

  // --- Undo -----------------------------------------------------------------
  function undo() {
    if (SeatStore.undo(ctx.store)) {
      setStatus('Undid last change')
      refreshDirtyState()
    }
  }
  ui.undoBtn.addEventListener('click', undo)

  window.addEventListener('keydown', (e) => {
    if (isTyping(e)) return
    if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'z') {
      e.preventDefault()
      undo()
    } else if (e.key === 'Delete' || e.key === 'Backspace') {
      e.preventDefault()
      deleteSelection()
    } else if (e.key === 'Escape') {
      ctx.setSelection([])
    }
  })

  // --- Save -----------------------------------------------------------------
  ui.saveBtn.addEventListener('click', async () => {
    const ops = SeatStore.computeOps(ctx.store)
    if (!ops.length) return
    ui.saveBtn.disabled = true
    setStatus('Saving…')
    try {
      await saveSeats(config.saveUrl, ops)
      const fresh = await loadEditorData(config.editorDataUrl)
      ctx.store = SeatStore.createStore(fresh.seats)
      ctx.selection.clear()
      setStatus(`Saved ${ops.length} change(s)`)
      refreshDirtyState()
    } catch (err) {
      setStatus(err.message, 'error')
      ui.saveBtn.disabled = false
    }
  })

  window.addEventListener('beforeunload', (e) => {
    if (SeatStore.isDirty(ctx.store)) {
      e.preventDefault()
      e.returnValue = ''
    }
  })

  // --- Boot -----------------------------------------------------------------
  initSelection(ctx)
  initAddSeat(ctx)
  initRowPanel(ctx, ui.rowInput)
  initNumberPanel(ctx, ui.numberInput)
  initLabelPanel(ctx, ui.labelInput)
  initZonePanel(ctx, ui.zoneInput)
  initFeaturePanel(ctx, ui.featureInput)
  initBlockPanel(ctx, ui.blockInput)
  initRadiusPanel(ctx, ui.radiusInput)
  initCoordinatePanels(ctx, ui.xInput, ui.yInput)
  render()
  refreshDirtyState()
  setStatus(`Loaded ${ctx.store.seats.size} seats`)
}
