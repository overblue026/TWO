function validate(message, file, input) {
  const duration = typeof input.voice_duration_ms === "string" && /^\d+$/.test(input.voice_duration_ms)
    ? Number(input.voice_duration_ms) : input.voice_duration_ms;
  if (!Number.isSafeInteger(duration) || duration < 1000) {
    throw new BadRequestError("语音时长过短或无效");
  }
  let waveform = input.voice_waveform;
  if (typeof waveform === "string") {
    if (waveform.length > 4096) throw new BadRequestError("Invalid voice waveform");
    try { waveform = JSON.parse(waveform); } catch (_) { throw new BadRequestError("Invalid voice waveform"); }
  }
  if (!Array.isArray(waveform) || waveform.length < 1 || waveform.length > 64 ||
      !waveform.every(value => typeof value === "number" && Number.isFinite(value) && value >= 0 && value <= 1)) {
    throw new BadRequestError("Invalid voice waveform");
  }
  const extension = file.originalName.toLowerCase().match(/\.(wav|m4a)$/)?.[1];
  if (!extension || file.size < 12) throw new BadRequestError("Invalid voice recording");
  // Inspect only the container header, regardless of recording length.
  let reader;
  try {
    reader = file.reader.open();
    const bytes = new Uint8Array(12);
    if (reader.read(bytes) !== 12) throw new Error("Incomplete header");
    const text = (start, end) => String.fromCharCode(...bytes.slice(start, end));
    if (extension === "wav" ? text(0, 4) !== "RIFF" || text(8, 12) !== "WAVE" : text(4, 8) !== "ftyp") {
      throw new Error("Invalid header");
    }
  } catch (_) {
    throw new BadRequestError("Invalid voice recording");
  } finally {
    reader?.close();
  }
  message.set("voice_duration_ms", duration);
  message.set("voice_waveform", waveform);
}

module.exports = { validate };
