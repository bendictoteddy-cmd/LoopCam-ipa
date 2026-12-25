import Foundation

/// The browser demo page served by the LAN server at "/". It plays
/// LoopCam's application-owned WebRTC stream in a plain <video> tag.
enum BrowserDemoPage {
    static let html = """
    <!doctype html>
    <html>
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>LoopCam stream</title>
    <style>
      body { margin: 0; background: #0d1117; color: #e6edf3; font-family: -apple-system, sans-serif;
             display: flex; flex-direction: column; align-items: center; gap: 16px; padding: 24px; }
      video { max-width: 100%; border-radius: 12px; background: #000; }
      button { background: #2ea44f; color: #fff; border: 0; border-radius: 8px; padding: 12px 24px; font-size: 16px; }
      #status { opacity: .8; }
    </style>
    </head>
    <body>
      <h2>LoopCam local stream</h2>
      <video id="video" autoplay playsinline muted></video>
      <button id="connect">Watch stream</button>
      <p id="status">Press the button, then keep this page open.</p>
      <script>
        const status = document.getElementById('status');
        const video = document.getElementById('video');
        let ws = null;
        let pc = null;
        const proto = location.protocol === 'https:' ? 'wss' : 'ws';
        function connect() {
          ws = new WebSocket(proto + '://' + location.host + '/ws');
          ws.onopen = () => status.textContent = 'Connected to LoopCam. Negotiating...';
          ws.onmessage = async (e) => {
            const msg = JSON.parse(e.data);
            if (msg.type === 'offer') {
              pc = new RTCPeerConnection();
              pc.ontrack = (ev) => { video.srcObject = ev.streams[0]; status.textContent = 'Streaming.'; };
              pc.onicecandidate = (ev) => {
                if (ev.candidate) ws.send(JSON.stringify({ type: 'candidate', peer: msg.peer, candidate: ev.candidate.candidate, sdpMid: ev.candidate.sdpMid, sdpMLineIndex: ev.candidate.sdpMLineIndex }));
              };
              await pc.setRemoteDescription({ type: 'offer', sdp: msg.sdp });
              const answer = await pc.createAnswer();
              await pc.setLocalDescription(answer);
              ws.send(JSON.stringify({ type: 'answer', peer: msg.peer, sdp: answer.sdp }));
            } else if (msg.type === 'candidate') {
              try { await pc.addIceCandidate({ candidate: msg.candidate, sdpMid: msg.sdpMid, sdpMLineIndex: msg.sdpMLineIndex }); } catch (err) {}
            }
          };
        }
        document.getElementById('connect').addEventListener('click', () => {
          status.textContent = 'Waiting for LoopCam to start the stream. Press Play in the app.';
          connect();
        });
      </script>
    </body>
    </html>
    """
}
