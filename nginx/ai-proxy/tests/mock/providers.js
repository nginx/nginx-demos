// Stands in for the OpenAI and Anthropic APIs in tests/ci.sh. Each handler checks the request the
// demo's proxy sends (API key, translated body, no client headers) and answers with a canned
// response in that provider's format.

function rejectClientHeaders(r) {
    // The demo's provider locations set proxy_pass_request_headers off.
    if (r.headersIn['X-User'] !== undefined) {
        r.return(400, JSON.stringify({error: {message: 'client headers were forwarded to the provider'}}));
        return true;
    }
    return false;
}

function openai(r) {
    if (rejectClientHeaders(r)) {
        return;
    }
    const key = (r.headersIn['Authorization'] || '').replace(/^Bearer /, '');
    if (key !== 'smoke-openai-key') {
        r.return(401, JSON.stringify({
            error: {message: `Incorrect API key provided: ${key}.`, type: 'invalid_request_error', param: null, code: 'invalid_api_key'}
        }));
        return;
    }
    const req = JSON.parse(r.requestText);
    r.return(200, JSON.stringify({
        id: 'chatcmpl-smoke',
        object: 'chat.completion',
        created: 0,
        model: req.model,
        choices: [{index: 0, message: {role: 'assistant', content: 'Hello from the OpenAI stand-in'}, finish_reason: 'stop'}],
        usage: {prompt_tokens: 7, completion_tokens: 5, total_tokens: 12}
    }));
}

function anthropic(r) {
    if (rejectClientHeaders(r)) {
        return;
    }
    if (r.headersIn['x-api-key'] !== 'smoke-anthropic-key' || r.headersIn['anthropic-version'] !== '2023-06-01') {
        r.return(401, JSON.stringify({type: 'error', error: {type: 'authentication_error', message: 'invalid x-api-key'}}));
        return;
    }
    const req = JSON.parse(r.requestText);
    // The proxy translates OpenAI requests: max_tokens is required, and system prompts move out of messages.
    if (!req.max_tokens || !Array.isArray(req.messages) || req.messages.some(m => m.role === 'system')) {
        r.return(400, JSON.stringify({type: 'error', error: {type: 'invalid_request_error', message: 'not an Anthropic Messages request'}}));
        return;
    }
    const system = (req.system || []).map(s => s.text).join(' ') || 'none';
    r.return(200, JSON.stringify({
        id: 'msg_smoke',
        type: 'message',
        role: 'assistant',
        model: req.model,
        content: [{type: 'text', text: `Hello from the Anthropic stand-in (max_tokens=${req.max_tokens}, system=${system})`}],
        stop_reason: 'end_turn',
        usage: {input_tokens: 8, output_tokens: 4}
    }));
}

export default {openai, anthropic};
