import test from 'node:test'; import assert from 'node:assert/strict'; import {validateProposal} from '../assets/js/proposal-validator.js';
const catalog=[{codigo:0,activo:true},{codigo:1,activo:true},{codigo:4,activo:true}];
test('accepts a unique command and clamps duration',()=>{const p=validateProposal({valido:true,transcripcion:'Avanza',codigo:1,duracion_ms:100},catalog);assert.equal(p.codigo,1);assert.equal(p.duracion_ms,250);});
test('rejects negation and multiple commands',()=>{assert.equal(validateProposal({valido:true,transcripcion:'No avances',codigo:1,duracion_ms:1000},catalog).valido,false);assert.equal(validateProposal({valido:true,transcripcion:'Avanza y gira',codigo:1,duracion_ms:1000},catalog).codigo,null);});
test('DETENER always has zero duration',()=>{assert.equal(validateProposal({valido:true,transcripcion:'Alto',codigo:0,duracion_ms:1000},catalog).duracion_ms,0);});
