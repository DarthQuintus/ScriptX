// MCPClient – Werkzeuge fremder MCP-Server im Script nutzen; nur in ScriptX.
// Welche Server es gibt, trägt nur der Nutzer im Host ein (Mac: Einstellungen › KI). Vor der ersten Nutzung fragt der Host
// je Script und Server nach. Der Host startet den Server als Programm und beendet ihn am Ende des Laufs.
import { Data } from './data.js';
import { Image } from './image.js';
import { msg } from './messages.js';

/** MCP-Inhalt → {text, images, data}; Unbekanntes (z. B. Ton) wird übergangen. */
function mcpResult(result) {
  const texts = [];
  const images = [];
  for (const part of Array.isArray(result.content) ? result.content : []) {
    if (!part) continue;
    if (part.type === 'text') texts.push(String(part.text ?? ''));
    else if (part.type === 'resource' && part.resource && typeof part.resource.text === 'string') texts.push(part.resource.text);
    else if (part.type === 'resource_link' && part.uri) texts.push(String(part.uri));
    else if (part.type === 'image' && part.data) {
      const bytes = Data.fromBase64String(part.data);
      const image = bytes && Image.fromData(bytes);
      if (image) images.push(image);
    }
  }
  return { text: texts.join('\n'), images, data: result.structuredContent ?? null };
}

export function createMCPClientClass(bridge) {
  return class MCPClient {
    constructor(server) {
      const name = String(server ?? '').trim();
      if (!name) throw new TypeError(msg('MCPClient: Name des Servers fehlt, z. B. new MCPClient("github").'));
      this._server = name;
    }

    get server() { return this._server; }

    /** [{name, description, parameters (JSON-Schema), readOnly, destructive}]; die Hinweise sind true, false oder null */
    async listTools() {
      const r = await bridge.call('mcp.listTools', { server: this._server });
      return r.tools.map((t) => ({
        name: t.name,
        description: t.description ?? '',
        parameters: t.inputSchema ?? { type: 'object', properties: {} },
        readOnly: t.annotations?.readOnlyHint ?? null,
        destructive: t.annotations?.destructiveHint ?? null,
      }));
    }

    /** Ruft ein Werkzeug auf: {text, images: [Image], data}. Meldet das Werkzeug einen Fehler, schlägt der Aufruf mit code "tool_error" fehl. */
    async callTool(name, args = {}) {
      const tool = String(name ?? '');
      if (!tool) throw new TypeError(msg('MCPClient.callTool: Name des Werkzeugs fehlt.'));
      if (args === null || typeof args !== 'object' || Array.isArray(args)) {
        throw new TypeError(msg('MCPClient.callTool: Argumente müssen ein Objekt sein.'));
      }
      const r = await bridge.call('mcp.callTool', { server: this._server, tool, arguments: args });
      const result = mcpResult(r);
      if (r.isError) {
        const error = new Error(result.text || msg('Das Werkzeug „{0}“ meldet einen Fehler.', tool));
        error.code = 'tool_error';
        throw error;
      }
      return result;
    }

    /** Beendet den Server vorzeitig; sonst endet er mit dem Lauf. Der nächste Aufruf startet ihn neu. */
    close() { bridge.callSync('mcp.close', { server: this._server }); }

    /** Namen der Server, die der Nutzer eingetragen hat */
    static async servers() { return (await bridge.call('mcp.servers')).servers; }
  };
}
