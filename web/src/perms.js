// Permissões de servidor (bitmask), espelhando o banco. O servidor é quem manda; aqui é só para a interface.
import { S } from './store.js';

export const PERM = {
  ADMIN: 1n,
  MANAGE_SERVER: 2n,
  MANAGE_ROLES: 4n,
  MANAGE_CHANNELS: 8n,
  KICK: 16n,
  BAN: 32n,
  MANAGE_MESSAGES: 64n,
  MANAGE_NICKNAMES: 128n,
  CHANGE_NICKNAME: 256n,
  MENTION_EVERYONE: 512n,
};

// lista para a tela de cargos (nome, descrição, perigo)
export const PERM_LIST = [
  ['ADMIN', 'Administrador', 'Faz tudo e ignora as outras permissões. Dê com cuidado.', true],
  ['MANAGE_SERVER', 'Gerenciar servidor', 'Mudar nome, ícone e gerar novo convite.'],
  ['MANAGE_ROLES', 'Gerenciar cargos', 'Criar, editar e dar cargos (abaixo do próprio).'],
  ['MANAGE_CHANNELS', 'Gerenciar canais', 'Criar, renomear e apagar canais.'],
  ['KICK', 'Expulsar membros', 'Remover pessoas do servidor.'],
  ['BAN', 'Banir membros', 'Remover e impedir que voltem.', true],
  ['MANAGE_MESSAGES', 'Gerenciar mensagens', 'Apagar mensagens de qualquer pessoa.'],
  ['MANAGE_NICKNAMES', 'Gerenciar apelidos', 'Mudar o apelido de outras pessoas.'],
  ['CHANGE_NICKNAME', 'Mudar o próprio apelido', 'Definir o próprio apelido no servidor.'],
  ['MENTION_EVERYONE', 'Marcar @everyone', 'Notificar todo mundo do servidor.'],
];

const DEFAULT_COLOR = '#c9cdd6';

/** cargos do servidor ordenados do mais alto para o mais baixo (sem o @everyone no fim fica por último) */
export const rolesOf = (sv) => (sv?.roles || []).slice().sort((a, b) => b.position - a.position);
/** ids dos cargos de um membro */
export const memberRoleIds = (sv, uid) => sv?.memberRoles?.[uid] || [];
/** cargos de um membro, do mais alto ao mais baixo */
export const rolesForMember = (sv, uid) => {
  const ids = new Set(memberRoleIds(sv, uid));
  return rolesOf(sv).filter((r) => !r.is_default && ids.has(r.id));
};

/** permissões efetivas do usuário no servidor (OR dos cargos + @everyone; dono/ADMIN = tudo) */
export function permsOf(sv, uid) {
  if (!sv) return 0n;
  if (sv.ownerId === uid) return ~0n;
  let mask = 0n;
  const ids = new Set(memberRoleIds(sv, uid));
  for (const r of sv.roles || []) if (r.is_default || ids.has(r.id)) mask |= BigInt(r.perms || 0);
  if (mask & PERM.ADMIN) return ~0n;
  return mask;
}
/** eu tenho essa permissão neste servidor? */
export const can = (sv, flag) => (permsOf(sv, S.uid) & (flag | PERM.ADMIN)) !== 0n;
/** posição do cargo mais alto (dono = infinito) */
export const topRole = (sv, uid) => (sv?.ownerId === uid ? Infinity : Math.max(0, ...rolesForMember(sv, uid).map((r) => r.position)));
/** posso agir sobre essa pessoa? (hierarquia: preciso estar acima) */
export const outranks = (sv, uid) => sv?.ownerId === S.uid || (uid !== sv?.ownerId && topRole(sv, S.uid) > topRole(sv, uid));

/** cor do nome: cor do cargo mais alto que tem cor */
export function colorOf(sv, uid) {
  if (!sv) return null;
  for (const r of rolesForMember(sv, uid)) if (r.color) return r.color;
  return null;
}
/** nome mostrado no servidor: apelido do servidor, senão o nome da pessoa */
export const serverNick = (sv, uid) => sv?.nicks?.[uid] || null;

/** maior cargo com "mostrar separado" que a pessoa tem (para agrupar a lista de membros) */
export const hoistRole = (sv, uid) => rolesForMember(sv, uid).find((r) => r.hoist) || null;
export const ROLE_DEFAULT_COLOR = DEFAULT_COLOR;
