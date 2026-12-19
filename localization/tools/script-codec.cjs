// ONScripter-RU script inspection and lossless rebuild utility.
// Byte permutation documented by the engine and VictoriqueMoe/umineko_script_decoder.
const fs = require('node:fs');
const zlib = require('node:zlib');
const inverse = Buffer.from(
  '376a095e7aaff5a4ba788458351e6b0c49c6c344409e6f65e4f6fe22e295c738' +
  'f01a82e05b2ad8e5ce2f7425ec59c0454b6443dcb0b9306d28d116bb66989290' +
  '2ca7f180c1d48bd6df242df7fb884d3c72f3db2b9373ef8583eec28d5cb20b94' +
  '3da83f1c4c6e037b1d5a51a17041d0aaa07ecdd515a91876c97d7f0e3a99bfab' +
  '3b143e9a04da02fd63d9fa9f4ee361be0711a61b19558e770a47e6f80dcfd733' +
  '231fbc62de9b295368e821b6345287cb0879f4676954e786eab4207101bd0631' +
  '0050c8b8ac5d577c89ebb7368ff2e156814ad28cf9ad60a542105f12b3ff4fdd' +
  '4626a217c5759127b58ad3132ec4e99d973932050fcacc48fcae96ed6c9cb1a3', 'hex');
const forward = Buffer.alloc(256);
inverse.forEach((v, i) => { forward[v] = i; });
function transform(input, table, a, b) {
  const output = Buffer.alloc(input.length);
  for (let i = 0; i < input.length; i++) output[i] = table[input[i] ^ a] ^ b;
  return output;
}
function decode(input) {
  if (input.length < 16 || !['ONS2', 'ASK2'].includes(input.toString('ascii', 0, 4))) throw Error('Unsupported script header');
  if (input.readUInt32LE(4) !== input.length - 16) throw Error('Invalid compressed length');
  const output = transform(zlib.inflateSync(transform(input.subarray(16), inverse, 0x86, 0x23)), inverse, 0x45, 0x71);
  if (output.length !== input.readUInt32LE(8)) throw Error('Invalid decoded length');
  return output;
}
function encode(text, originalHeader) {
  const body = transform(zlib.deflateSync(transform(text, forward, 0x71, 0x45)), forward, 0x23, 0x86);
  const header = Buffer.from(originalHeader.subarray(0, 16));
  header.writeUInt32LE(body.length, 4);
  header.writeUInt32LE(text.length, 8);
  return Buffer.concat([header, body]);
}
module.exports = { decode, encode };
if (require.main === module) {
  const [operation, source, destination, template] = process.argv.slice(2);
  if (!source || !destination || !['decode', 'encode'].includes(operation)) throw Error('Usage: node script-codec.cjs decode input.file output.txt | encode input.txt output.file original.file');
  if (fs.existsSync(destination)) throw Error('Refusing to overwrite existing output');
  const input = fs.readFileSync(source);
  const output = operation === 'decode' ? decode(input) : encode(input, fs.readFileSync(template));
  fs.writeFileSync(destination, output, { flag: 'wx' });
  console.log(`${operation}: ${output.length} bytes -> ${destination}`);
}
