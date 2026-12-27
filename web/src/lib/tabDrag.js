// The strip uses equal-width tabs. Measure it once, keeping pointer coordinates in
// screen pixels and scroll positions and transforms in the tablet's own CSS pixels.
export function dragTab(event, strip, from, [first, last], preview, finish) {
    const handle = event.currentTarget
    const { pointerId, clientX: start, clientY: startY } = event
    const box = strip.getBoundingClientRect()
    const item = handle.parentElement.getBoundingClientRect()
    const scale = box.width / strip.clientWidth
    const step = (strip.children[1].getBoundingClientRect().left - strip.children[0].getBoundingClientRect().left) / scale
    const scroll = strip.scrollLeft
    const left = (item.left - box.left) / scale + scroll
    const width = item.width / scale
    const min = (first - from) * step
    const max = (last - from) * step
    const minScroll = first * step
    const maxScroll = strip.scrollWidth - strip.clientWidth - (strip.children.length - 1 - last) * step
    let x = start, offset = 0, to, frame, lastTime

    function position() {
        offset = Math.max(min, Math.min(max, (x - start) / scale + strip.scrollLeft - scroll))
        to = from + Math.round(offset / step)
        preview({ from, to, offset, width, left: left + (to - from) * step })
    }

    // Keep scrolling while the pointer rests at an edge, even between pointer events.
    function autoScroll(now) {
        frame = null
        const edge = 42 * scale
        const distance = x - Math.max(box.left + edge, Math.min(box.right - edge, x))
        if (!distance) return
        const speed = Math.sign(distance) * Math.min(1, Math.max(0.2, Math.abs(distance) / edge))
        const before = strip.scrollLeft
        const next = before + speed * Math.max(0, Math.min(32, now - lastTime)) * 0.8
        lastTime = now
        // Stop at the end of this tab's pinned or unpinned group.
        if (speed < 0) strip.scrollLeft = Math.min(before, Math.max(next, minScroll))
        else strip.scrollLeft = Math.max(before, Math.min(next, maxScroll))
        if (strip.scrollLeft !== before) position()
        else if (Math.abs(next - before) >= 1) return
        frame = requestAnimationFrame(autoScroll)
    }

    function move(e) {
        if (e.pointerId !== pointerId) return
        x = e.clientX
        if (to == null && Math.hypot(x - start, e.clientY - startY) < 5) return
        position()
        if (frame == null) {
            lastTime = performance.now()
            frame = requestAnimationFrame(autoScroll)
        }
    }

    function end(e) {
        if (e?.pointerId != null && e.pointerId !== pointerId) return
        const drop = e?.type === 'pointerup'
        if (drop && to != null) {
            x = e.clientX
            position()
        }
        listeners.abort()
        cancelAnimationFrame(frame)
        if (handle.hasPointerCapture(pointerId)) handle.releasePointerCapture(pointerId)
        if (!drop) strip.scrollLeft = scroll
        finish(drop ? to : null, !drop || to != null)
    }

    const listeners = new AbortController()
    const options = { signal: listeners.signal }
    handle.setPointerCapture(pointerId)
    handle.addEventListener('pointermove', move, options)
    handle.addEventListener('pointerup', end, options)
    handle.addEventListener('pointercancel', end, options)
    handle.addEventListener('lostpointercapture', end, options)
    window.addEventListener('blur', end, options)
    return end
}
