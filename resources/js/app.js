document.addEventListener('DOMContentLoaded', () => {
  const flash = document.querySelector('.flash');
  if (flash) {
    window.setTimeout(() => flash.classList.add('fade-out'), 3500);
  }

  const uploadForm = document.querySelector('form.upload-form');
  if (!uploadForm) return;

  const audioInput = uploadForm.querySelector('input[type="file"][name="audio"]');
  const status = uploadForm.querySelector('[data-id3-status]');
  if (!audioInput) return;

  const fields = {
    title: uploadForm.querySelector('[name="title"]'),
    artist: uploadForm.querySelector('[name="artist"]'),
    album: uploadForm.querySelector('[name="album"]'),
    year: uploadForm.querySelector('[name="year"]'),
    genre: uploadForm.querySelector('[name="genre"]'),
    notes: uploadForm.querySelector('[name="notes"]')
  };

  audioInput.addEventListener('change', async () => {
    const file = audioInput.files && audioInput.files[0];
    if (!file) return;

    setStatus('ID3-tags worden gelezen...');

    try {
      const tags = await readAudioTags(file);
      const found = Object.values(tags).some(value => value && String(value).trim() !== '');
      if (!found) {
        setStatus('Geen ID3-tags gevonden. Vul de metadata handmatig in.');
        suggestTitleFromFilename(file.name);
        return;
      }

      fillField(fields.title, tags.title);
      fillField(fields.artist, tags.artist, true);
      fillField(fields.album, tags.album);
      fillField(fields.year, tags.year);
      fillField(fields.genre, tags.genre);
      fillField(fields.notes, tags.comment);

      const labels = [];
      if (tags.title) labels.push('titel');
      if (tags.artist) labels.push('artiest');
      if (tags.album) labels.push('album');
      if (tags.year) labels.push('jaar');
      if (tags.genre) labels.push('genre');
      setStatus('ID3-tags overgenomen: ' + labels.join(', ') + '. Controleer de velden vóór opslaan.');
    } catch (error) {
      console.warn('ID3 uitlezen mislukt:', error);
      setStatus('ID3-tags konden niet worden gelezen. Vul de metadata handmatig in.');
      suggestTitleFromFilename(file.name);
    }
  });

  function setStatus(message) {
    if (status) status.textContent = message;
  }

  function fillField(field, value, overwriteDefault = false) {
    if (!field || !value) return;
    const current = field.value.trim();
    if (current === '' || overwriteDefault || current.toLowerCase() === 'rondiekon') {
      field.value = String(value).trim();
    }
  }

  function suggestTitleFromFilename(name) {
    const titleField = fields.title;
    if (!titleField || titleField.value.trim() !== '') return;
    const clean = name.replace(/^.*[\\/]/, '').replace(/\.[^.]+$/, '').replace(/[_-]+/g, ' ').trim();
    if (clean) titleField.value = clean;
  }
});

async function readAudioTags(file) {
  const extension = file.name.split('.').pop().toLowerCase();
  if (extension !== 'mp3') {
    return {};
  }

  const startSize = Math.min(file.size, 512 * 1024);
  const startBuffer = await file.slice(0, startSize).arrayBuffer();
  const tags = parseID3v2(startBuffer);
  if (Object.values(tags).some(value => value && String(value).trim() !== '')) {
    return tags;
  }

  if (file.size >= 128) {
    const endBuffer = await file.slice(file.size - 128, file.size).arrayBuffer();
    return parseID3v1(endBuffer);
  }
  return {};
}

function parseID3v2(buffer) {
  const view = new DataView(buffer);
  const bytes = new Uint8Array(buffer);
  if (bytes.length < 10 || ascii(bytes, 0, 3) !== 'ID3') return {};

  const version = bytes[3];
  const flags = bytes[5];
  const tagSize = synchsafe(bytes[6], bytes[7], bytes[8], bytes[9]);
  let offset = 10;
  const end = Math.min(bytes.length, 10 + tagSize);

  if (flags & 0x40 && offset + 4 <= end) {
    const extSize = version === 4 ? synchsafe(bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3]) : view.getUint32(offset);
    offset += Math.max(4, extSize);
  }

  const tags = {};
  while (offset < end) {
    const frame = readFrame(bytes, view, offset, version);
    if (!frame) break;
    offset = frame.nextOffset;
    if (!frame.id || frame.id.replace(/\0/g, '') === '') break;
    if (frame.size <= 0 || frame.dataStart + frame.size > bytes.length) continue;

    const data = bytes.slice(frame.dataStart, frame.dataStart + frame.size);
    const value = decodeFrameValue(frame.id, data);
    if (!value) continue;

    if (frame.id === 'TIT2' || frame.id === 'TT2') tags.title = value;
    else if (frame.id === 'TPE1' || frame.id === 'TP1') tags.artist = value;
    else if (frame.id === 'TALB' || frame.id === 'TAL') tags.album = value;
    else if (frame.id === 'TYER' || frame.id === 'TDRC' || frame.id === 'TDOR' || frame.id === 'TYE') tags.year = extractYear(value);
    else if (frame.id === 'TCON' || frame.id === 'TCO') tags.genre = cleanGenre(value);
    else if (frame.id === 'COMM' || frame.id === 'COM') tags.comment = value;
  }
  return tags;
}

function readFrame(bytes, view, offset, version) {
  if (version === 2) {
    if (offset + 6 > bytes.length) return null;
    const id = ascii(bytes, offset, 3);
    const size = (bytes[offset + 3] << 16) | (bytes[offset + 4] << 8) | bytes[offset + 5];
    return { id, size, dataStart: offset + 6, nextOffset: offset + 6 + size };
  }

  if (offset + 10 > bytes.length) return null;
  const id = ascii(bytes, offset, 4);
  const size = version === 4
    ? synchsafe(bytes[offset + 4], bytes[offset + 5], bytes[offset + 6], bytes[offset + 7])
    : view.getUint32(offset + 4);
  return { id, size, dataStart: offset + 10, nextOffset: offset + 10 + size };
}

function decodeFrameValue(id, data) {
  if (!data || data.length === 0) return '';

  if (id === 'COMM' || id === 'COM') {
    const encoding = data[0];
    let start = 4;
    while (start < data.length && data[start] !== 0) start++;
    start += 1;
    return decodeText(data.slice(start), encoding);
  }

  if (id[0] === 'T') {
    return decodeText(data.slice(1), data[0]);
  }
  return '';
}

function decodeText(data, encoding) {
  if (!data || data.length === 0) return '';
  let enc = 'iso-8859-1';
  if (encoding === 1) enc = hasUTF16BOM(data) ? 'utf-16' : 'utf-16le';
  else if (encoding === 2) enc = 'utf-16be';
  else if (encoding === 3) enc = 'utf-8';

  let text;
  try {
    text = new TextDecoder(enc).decode(data);
  } catch (_) {
    text = new TextDecoder('utf-8').decode(data);
  }
  return text.replace(/\u0000/g, ' ').replace(/\s+/g, ' ').trim();
}

function parseID3v1(buffer) {
  const bytes = new Uint8Array(buffer);
  if (bytes.length !== 128 || ascii(bytes, 0, 3) !== 'TAG') return {};
  return {
    title: decodeLatin(bytes.slice(3, 33)),
    artist: decodeLatin(bytes.slice(33, 63)),
    album: decodeLatin(bytes.slice(63, 93)),
    year: decodeLatin(bytes.slice(93, 97)),
    comment: decodeLatin(bytes.slice(97, 127))
  };
}

function ascii(bytes, start, length) {
  return Array.from(bytes.slice(start, start + length)).map(code => String.fromCharCode(code)).join('');
}

function decodeLatin(bytes) {
  return new TextDecoder('iso-8859-1').decode(bytes).replace(/\u0000/g, '').trim();
}

function synchsafe(a, b, c, d) {
  return (a << 21) | (b << 14) | (c << 7) | d;
}

function hasUTF16BOM(data) {
  return data.length >= 2 && ((data[0] === 0xff && data[1] === 0xfe) || (data[0] === 0xfe && data[1] === 0xff));
}

function extractYear(value) {
  const match = String(value).match(/\d{4}/);
  return match ? match[0] : value;
}

function cleanGenre(value) {
  return String(value).replace(/^\((\d+)\)/, '').trim();
}
