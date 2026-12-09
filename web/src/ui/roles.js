// Configurações do servidor com abas: visão geral, cargos, membros e banidos (estilo Discord).
import { html, useState, useEffect, cx } from '../lib.js';
import { useS, S } from '../store.js';
import { Icon } from '../icons.js';
import * as api from '../api.js';
import { Modal, Avatar, Field, pickFile, shrinkImage } from './common.js';
import { toast, openModal, closeModal, run } from '../actions.js';
import { PERM, PERM_LIST, rolesOf, rolesForMember, memberRoleIds, can, outranks, colorOf, serverNick, topRole } from '../perms.js';

const safe = (p, ok) => run(p, ok).catch(() => {});
const ROLE_COLORS = ['#5865f2', '#0a84ff', '#30d1c8', '#30d158', '#b6ff5c', '#ffd60a', '#ff9f0a', '#ff6a8a', '#ff375f', '#bf5af2', '#e67e22', '#95a5a6', '#c9cdd6'];

const Toggle = ({ on, onChange, disabled }) => html`
  <button type="button" class=${cx('rl-toggle', on && 'on')} disabled=${disabled} onClick=${() => onChange(!on)} aria-pressed=${on}><i></i></button>`;

export function ServerSettings({ id, tab: tab0 = 'overview' }) {
  const sv = useS((s) => s.servers[id]);
  const [tab, setTab] = useState(tab0);
  if (!sv) return null;
  const owner = sv.ownerId === S.uid;
  const tabs = [
    ['overview', 'Visão geral', 'settings', can(sv, PERM.MANAGE_SERVER)],
    ['roles', 'Cargos', 'shield', can(sv, PERM.MANAGE_ROLES)],
    ['members', 'Membros', 'users', true],
    ['bans', 'Banidos', 'lock', can(sv, PERM.BAN)],
  ].filter((t) => t[3]);
  return html`
    <${Modal} title=${'Servidor · ' + sv.name} wide class="srv-set">
      <div class="srv-tabs">
        <nav class="srv-nav">${tabs.map(([k, label, icon]) => html`
          <button key=${k} class=${cx('srv-navi', tab === k && 'on')} onClick=${() => setTab(k)}><${Icon} n=${icon} s=${16} /> ${label}</button>`)}
        </nav>
        <div class="srv-body">
          ${tab === 'overview' ? html`<${Overview} sv=${sv} owner=${owner} />`
            : tab === 'roles' ? html`<${RolesTab} sv=${sv} />`
            : tab === 'members' ? html`<${MembersTab} sv=${sv} />`
            : html`<${BansTab} sv=${sv} />`}
        </div>
      </div>
    <//>`;
}

function Overview({ sv, owner }) {
  const [name, setName] = useState(sv.name);
  const setIcon = async () => {
    const f = await pickFile();
    if (!f) return;
    const [a] = await api.uploadFiles([await shrinkImage(f, 256)]);
    await safe(api.updateServer(sv.id, { icon: a.url }), 'Ícone atualizado.');
  };
  return html`
    <div class="stack">
      <div class="row center">
        <button class="icon-pick" onClick=${setIcon}>${sv.icon ? html`<img src=${sv.icon} alt="" />` : html`<${Icon} n="image" s=${26} /><small>Ícone</small>`}</button>
        <div class="grow stack">
          <${Field} label="Nome"><input value=${name} maxlength="48" onInput=${(e) => setName(e.target.value)} /><//>
          <button class="gbtn primary" disabled=${!name.trim() || name === sv.name} onClick=${() => safe(api.updateServer(sv.id, { name }), 'Salvo.')}>Salvar nome</button>
        </div>
      </div>
      <${Field} label="Convite atual"><div class="code-box"><b>${sv.invite}</b>
        <button class="gbtn sm" onClick=${() => safe(api.updateServer(sv.id, { resetInvite: true }), 'Novo convite gerado.')}>Gerar novo</button></div><//>
      <p class="muted small">Compartilhe o código <b>${sv.invite}</b> para a galera entrar em <b>+ → Tenho um convite</b>.</p>
    </div>`;
}

// -------- cargos --------
function RolesTab({ sv }) {
  const [sel, setSel] = useState(null);
  const roles = rolesOf(sv);
  const editing = roles.find((r) => r.id === sel);
  const create = () => api.createRole(sv.id).then(() => toast('Cargo criado.')).catch((e) => toast(e.message, 'err'));
  if (editing) return html`<${RoleEditor} sv=${sv} role=${editing} onBack=${() => setSel(null)} />`;
  return html`
    <div class="stack">
      <div class="row between"><p class="muted small" style="margin:0">Membros usam a cor e as permissões do cargo mais alto. Arraste a hierarquia pela ordem (o de cima manda).</p>
        <button class="gbtn sm primary" onClick=${create}><${Icon} n="plus" s=${15} /> Criar cargo</button></div>
      <div class="rl-list">
        ${roles.map((r) => html`
          <button key=${r.id} class="rl-item" onClick=${() => !r.is_default && setSel(r.id)} disabled=${r.is_default}>
            <span class="rl-dot" style=${`background:${r.color || '#c9cdd6'}`}></span>
            <span class="grow" style=${r.color ? `color:${r.color}` : ''}>${r.name}</span>
            ${r.hoist ? html`<${Icon} n="eye" s=${14} class="muted" />` : null}
            <small class="muted">${countWith(sv, r.id)} ${countWith(sv, r.id) === 1 ? 'membro' : 'membros'}</small>
            ${r.is_default ? html`<small class="muted">base</small>` : html`<${Icon} n="right" s=${15} class="muted" />`}
          </button>`)}
      </div>
    </div>`;
}
const countWith = (sv, rid) => Object.values(sv.memberRoles || {}).filter((ids) => ids.includes(rid)).length;

function RoleEditor({ sv, role, onBack }) {
  const [f, setF] = useState({ name: role.name, color: role.color, perms: BigInt(role.perms || 0), hoist: role.hoist, mentionable: role.mentionable });
  const [busy, setBusy] = useState(false);
  const def = role.is_default;
  const permOn = (flag) => (f.perms & flag) !== 0n;
  const togglePerm = (flag) => setF((x) => ({ ...x, perms: permOn(flag) ? x.perms & ~flag : x.perms | flag }));
  const save = async () => {
    setBusy(true);
    try {
      await api.updateRole(sv.id, role.id, { name: f.name.trim() || role.name, color: f.color, perms: f.perms.toString(), hoist: f.hoist, mentionable: f.mentionable });
      toast('Cargo salvo.'); onBack();
    } catch (e) { toast(e.message, 'err'); } finally { setBusy(false); }
  };
  const del = () => openModal('confirm', { title: 'Apagar cargo', text: `Apagar "${role.name}"? Quem tem esse cargo perde a cor e as permissões dele.`, cta: 'Apagar', action: () => api.deleteRole(sv.id, role.id).then(() => { toast('Cargo apagado.'); onBack(); }).catch((e) => toast(e.message, 'err')) });
  return html`
    <div class="stack">
      <div class="row between"><button class="gbtn sm" onClick=${onBack}><${Icon} n="back" s=${15} /> Cargos</button>
        ${!def ? html`<button class="gbtn sm danger" onClick=${del}><${Icon} n="trash" s=${14} /> Apagar</button>` : null}</div>
      ${!def ? html`
        <${Field} label="Nome do cargo"><input value=${f.name} maxlength="40" onInput=${(e) => setF({ ...f, name: e.target.value })} /><//>
        <div class="field"><span class="field-label">Cor</span>
          <div class="rl-colors">
            <button class=${cx('rl-swatch', !f.color && 'on')} onClick=${() => setF({ ...f, color: null })} title="Sem cor"><${Icon} n="x" s=${13} /></button>
            ${ROLE_COLORS.map((c) => html`<button key=${c} class=${cx('rl-swatch', f.color === c && 'on')} style=${`background:${c}`} onClick=${() => setF({ ...f, color: c })}></button>`)}
            <label class="rl-swatch custom" title="Cor personalizada"><input type="color" value=${f.color || '#5865f2'} onInput=${(e) => setF({ ...f, color: e.target.value })} /><${Icon} n="brush" s=${13} /></label>
          </div>
        </div>
        <div class="rl-row"><div><b>Mostrar separado na lista</b><small class="muted">Agrupa quem tem esse cargo no topo da lista de membros.</small></div><${Toggle} on=${f.hoist} onChange=${(v) => setF({ ...f, hoist: v })} /></div>
      ` : html`<p class="muted small">Este é o <b>@everyone</b>: as permissões aqui valem para todo mundo do servidor. Não tem cor nem nome.</p>`}
      <div class="rl-row"><div><b>Pode ser mencionado</b><small class="muted">Qualquer um pode notificar quem tem esse cargo.</small></div><${Toggle} on=${f.mentionable} onChange=${(v) => setF({ ...f, mentionable: v })} /></div>
      <div class="field"><span class="field-label">Permissões</span>
        <div class="rl-perms">
          ${PERM_LIST.map(([key, label, desc, danger]) => html`
            <div key=${key} class=${cx('rl-perm', danger && 'danger')}>
              <div><b>${label}</b><small class="muted">${desc}</small></div>
              <${Toggle} on=${permOn(PERM[key])} onChange=${() => togglePerm(PERM[key])} />
            </div>`)}
        </div>
      </div>
      <button class="gbtn primary" disabled=${busy} onClick=${save}>${busy ? 'Salvando…' : 'Salvar cargo'}</button>
    </div>`;
}

// -------- membros: dar cargos, expulsar, banir --------
function MembersTab({ sv }) {
  const [q, setQ] = useState('');
  const ids = sv.members.filter((uid) => { const n = (serverNick(sv, uid) || S.users[uid]?.displayName || '').toLowerCase(); return !q || n.includes(q.toLowerCase()); });
  return html`
    <div class="stack">
      <input class="srv-search" placeholder="Buscar membro" value=${q} onInput=${(e) => setQ(e.target.value)} />
      <div class="mr-list">${ids.map((uid) => html`<${MemberRow} key=${uid} sv=${sv} uid=${uid} />`)}</div>
    </div>`;
}

function MemberRow({ sv, uid }) {
  const u = useS((s) => s.users[uid]);
  const [open, setOpen] = useState(false);
  if (!u) return null;
  const owner = sv.ownerId === uid;
  const myRoles = rolesForMember(sv, uid);
  const assignable = rolesOf(sv).filter((r) => !r.is_default && (sv.ownerId === S.uid || r.position < topRole(sv, S.uid)));
  const has = (rid) => memberRoleIds(sv, uid).includes(rid);
  const canRoles = can(sv, PERM.MANAGE_ROLES) && (owner ? false : outranks(sv, uid) || sv.ownerId === S.uid);
  return html`
    <div class="mr-row">
      <div class="mr-top">
        <${Avatar} id=${uid} size=${34} status />
        <span class="grow"><b style=${colorOf(sv, uid) ? `color:${colorOf(sv, uid)}` : ''}>${serverNick(sv, uid) || u.displayName}</b>
          ${owner ? html`<small class="muted"><${Icon} n="crown" s=${12} class="crown" /> Dono</small>` : html`<small class="muted">@${u.username}</small>`}</span>
        ${canRoles ? html`<button class="gbtn sm" onClick=${() => setOpen(!open)}><${Icon} n="tag" s=${14} /> Cargos</button>` : null}
        ${!owner && outranks(sv, uid) && can(sv, PERM.KICK) ? html`<button class="gbtn sm danger" title="Expulsar" onClick=${() => openModal('confirm', { title: 'Expulsar', text: `Expulsar ${u.displayName} do servidor?`, cta: 'Expulsar', action: () => safe(api.kickMember(sv.id, uid), 'Expulso.') })}><${Icon} n="logout" s=${14} /></button>` : null}
        ${!owner && outranks(sv, uid) && can(sv, PERM.BAN) ? html`<button class="gbtn sm danger" title="Banir" onClick=${() => openModal('prompt', { title: `Banir ${u.displayName}`, label: 'Motivo (opcional)', max: 200, onSave: (r) => safe(api.banMember(sv.id, uid, r), 'Banido.') })}><${Icon} n="lock" s=${14} /></button>` : null}
      </div>
      ${myRoles.length ? html`<div class="mr-chips">${myRoles.map((r) => html`<span key=${r.id} class="mr-chip" style=${`--rc:${r.color || '#c9cdd6'}`}>${r.name}${canRoles ? html`<button onClick=${() => safe(api.setMemberRole(sv.id, uid, r.id, false))} aria-label="Tirar">${'×'}</button>` : null}</span>`)}</div>` : null}
      ${open && canRoles ? html`<div class="mr-add">${assignable.filter((r) => !has(r.id)).map((r) => html`
        <button key=${r.id} class="mr-add-x" style=${`--rc:${r.color || '#c9cdd6'}`} onClick=${() => safe(api.setMemberRole(sv.id, uid, r.id, true))}>+ ${r.name}</button>`)}
        ${assignable.filter((r) => !has(r.id)).length === 0 ? html`<small class="muted">Sem cargos para adicionar.</small>` : null}</div>` : null}
    </div>`;
}

// -------- banidos --------
function BansTab({ sv }) {
  const [bans, setBans] = useState(null);
  const load = () => api.loadBans(sv.id).then(setBans).catch(() => setBans([]));
  useEffect(() => { load(); }, [sv.id]);
  if (!bans) return html`<p class="muted">Carregando…</p>`;
  if (!bans.length) return html`<p class="muted">Ninguém banido.</p>`;
  return html`<div class="mr-list">${bans.map((b) => {
    const u = S.users[b.user_id];
    return html`<div class="mr-row"><div class="mr-top">
      <${Avatar} id=${b.user_id} size=${34} />
      <span class="grow"><b>${u?.displayName || 'Usuário'}</b><small class="muted">${b.reason || 'Sem motivo'}</small></span>
      <button class="gbtn sm" onClick=${() => api.unbanMember(sv.id, b.user_id).then(() => { toast('Banimento removido.'); load(); }).catch((e) => toast(e.message, 'err'))}>Desbanir</button>
    </div></div>`;
  })}</div>`;
}
