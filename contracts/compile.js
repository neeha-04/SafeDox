const solc = require('solc');
const fs = require('fs');

const source = fs.readFileSync('SafeDox.sol', 'utf8');

const input = {
  language: 'Solidity',
  sources: { 'SafeDox.sol': { content: source } },
  settings: {
    outputSelection: { '*': { '*': ['abi', 'evm.bytecode.object'] } },
    optimizer: { enabled: true, runs: 200 }
  }
};

const output = JSON.parse(solc.compile(JSON.stringify(input)));

let hasError = false;
if (output.errors) {
  for (const err of output.errors) {
    console.log(err.severity.toUpperCase() + ':', err.formattedMessage);
    if (err.severity === 'error') hasError = true;
  }
}
if (hasError) { console.log('COMPILATION FAILED'); process.exit(1); }

const contract = output.contracts['SafeDox.sol']['SafeDox'];
fs.writeFileSync('SafeDox_ABI.json', JSON.stringify(contract.abi, null, 2));
fs.writeFileSync('SafeDox_bytecode.txt', contract.evm.bytecode.object);
console.log('COMPILATION SUCCESS');
console.log('ABI written to SafeDox_ABI.json');
console.log('Bytecode length:', contract.evm.bytecode.object.length);
