// --- Module Summary ---
// What: AudioWorklet that hands microphone samples to app.js in batches of 4096, so the main thread is not flooded.
// Connects to: app.js (AudioWorkletNode 'opname', port messages of Float32Array).
// Phase: 10 — implementation 2026-12-16.
// Decisions: B23; first input channel only; outputs silence.
class Opname extends AudioWorkletProcessor {
  constructor() {
    super();
    this.batch = new Float32Array(4096);
    this.filled = 0;
  }
  process(inputs) {
    const channel = inputs[0] && inputs[0][0];
    if (!channel) return true;
    for (let i = 0; i < channel.length; i++) {
      this.batch[this.filled++] = channel[i];
      if (this.filled === this.batch.length) {
        this.port.postMessage(this.batch, [this.batch.buffer]);
        this.batch = new Float32Array(4096);
        this.filled = 0;
      }
    }
    return true;
  }
}
registerProcessor('opname', Opname);
