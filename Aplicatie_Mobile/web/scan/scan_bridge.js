/* All image pixels stay in this browser. Model/code files load only on demand. */
(() => {
  'use strict';
  const base = new URL('scan/', document.baseURI);
  const scriptLoads = new Map();
  function loadScript(relative) {
    const url = new URL(relative, base).href;
    if (!scriptLoads.has(url)) {
      scriptLoads.set(url, new Promise((resolve, reject) => {
        const script = document.createElement('script');
        script.src = url;
        script.onload = resolve;
        script.onerror = () => { scriptLoads.delete(url); reject(new Error('Modelul nu s-a putut încărca.')); };
        document.head.appendChild(script);
      }));
    }
    return scriptLoads.get(url);
  }
  async function imageCanvas(path) {
    // XFile supplies a blob URL. No network request contains the photo or its text.
    if (!path.startsWith('blob:') && !path.startsWith('data:image/')) throw new Error('Format de imagine nesuportat.');
    const image = new Image();
    image.src = path;
    await image.decode();
    const limit = 2600;
    const ratio = Math.min(1, limit / Math.max(image.naturalWidth, image.naturalHeight));
    const canvas = document.createElement('canvas');
    canvas.width = Math.max(1, Math.round(image.naturalWidth * ratio));
    canvas.height = Math.max(1, Math.round(image.naturalHeight * ratio));
    const context = canvas.getContext('2d', { willReadFrequently: true });
    if (!context) throw new Error('Browserul nu poate citi imaginea.');
    context.fillStyle = '#fff';
    context.fillRect(0, 0, canvas.width, canvas.height);
    context.drawImage(image, 0, 0, canvas.width, canvas.height);
    image.src = '';
    return { canvas, context };
  }
  window.manusaReadImageText = async (path) => {
    let worker;
    let canvas;
    try {
      await loadScript('vendor/tesseract.min.js');
      ({ canvas } = await imageCanvas(path));
      worker = await Tesseract.createWorker('ron+eng', Tesseract.OEM.LSTM_ONLY, {
        workerPath: new URL('vendor/worker.min.js', base).href,
        corePath: new URL('vendor/tesseract-core/', base).href,
        langPath: new URL('vendor/tessdata/', base).href,
        gzip: false,
        workerBlobURL: false,
        legacyCore: false,
        legacyLang: false,
      });
      await worker.setParameters({ tessedit_pageseg_mode: Tesseract.PSM.AUTO, preserve_interword_spaces: '1' });
      const result = await worker.recognize(canvas, {}, { text: true });
      return JSON.stringify({ text: result.data.text || '', confidence: result.data.confidence });
    } finally {
      if (worker) await worker.terminate();
      if (canvas) { canvas.width = 0; canvas.height = 0; }
    }
  };
  window.manusaReadImageCodes = async (path) => {
    let canvas;
    try {
      await loadScript('vendor/zxing/index.js');
      ZXingWASM.prepareZXingModule({ overrides: { locateFile: (name) => new URL(`vendor/zxing/${name}`, base).href } });
      let context;
      ({ canvas, context } = await imageCanvas(path));
      const results = await ZXingWASM.readBarcodes(context.getImageData(0, 0, canvas.width, canvas.height), {
        formats: ['QRCode', 'DataMatrix', 'EAN13', 'EAN8', 'UPCA', 'Code128'],
        tryHarder: true,
        maxNumberOfSymbols: 16,
        textMode: 'Plain',
      });
      return JSON.stringify(results.filter((result) => result.isValid && result.text).map((result) => result.text));
    } finally {
      if (canvas) { canvas.width = 0; canvas.height = 0; }
    }
  };
  window.manusaReleaseImage = (path) => { if (path.startsWith('blob:')) URL.revokeObjectURL(path); };
})();
