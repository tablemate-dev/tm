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
        '  FOREACH l IN Legs',
        '  MUSTBE SUM(x.Used FOR x IN Legs[From = l.To]) <= 1',
        'OBJECTIVE Used',
        '  MINIMIZE COUNT(Legs[Used = 1]) + l',
        'SOLVE Used WITHOUT Legs',
    ].join('\n');
    assert.deepStrictEqual(types(text), [
        '1:Legs=table', '2:Legs=table*', '3:From=column*', '3:To=column*', '4:Used=column*',
        '6:l=variable*', '6:Legs=table',
        '7:x=variable', '7:Used=column', '7:x=variable*', '7:Legs=table', '7:From=column', '7:l=variable', '7:To=column',
        '9:Legs=table', '9:Used=column',
    ]);
});
