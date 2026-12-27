// node --test tools/vscode-tablemate/
const test = require('node:test');
const assert = require('node:assert');
const { scan } = require('./extension.js');

const types = (text) => scan(text).map(({ token, type, declaration }) =>
    `${token.line + 1}:${token.text}=${type}${declaration ? '*' : ''}`);

test('declared names keep their type everywhere; a block\'s names stay in their block', () => {
    const text = [
        'ANSWER Legs',
        'TABLE Legs  # Legs in a comment',
        '  KNOWN (From, To) IN ((A, B))',
        '  UNKNOWN Used IN 0..1',
        'CONSTRAINT Legs',
        '  FOREACH l IN Legs[From IN (1, 2), To = 3],',
        '          m IN Legs',
        '  MUSTBE SUM(x.Used FOR x IN Legs[From = l.To], y IN Legs) <= 1',
        'OBJECTIVE Used',
        '  MINIMIZE COUNT(Legs[Used = 1]) + l',
        'SOLVE Used THEN From WITHOUT Legs',
    ].join('\n');
    assert.deepStrictEqual(types(text), [
        '1:Legs=table', '2:Legs=table*', '3:From=column*', '3:To=column*', '4:Used=column*',
        '6:l=variable*', '6:Legs=table', '6:From=column', '6:To=column', '7:m=variable*', '7:Legs=table',
        '8:x=variable', '8:Used=column', '8:x=variable*', '8:Legs=table', '8:From=column', '8:l=variable', '8:To=column',
        '8:y=variable*', '8:Legs=table',
        '10:Legs=table', '10:Used=column',
    ]);
});
