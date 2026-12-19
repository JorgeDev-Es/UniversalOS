import QtQuick
import QtMultimedia

// Lazy-loaded multimedia engine: QtMultimedia + FFmpeg plugins are only loaded when opening a video/audio file.
QtObject {
    id: eng
    property var vw: null

    readonly property real position: player.position
    readonly property real duration: Math.max(1, player.duration)
    readonly property real rawDuration: player.duration
    readonly property bool playing: player.playbackState === MediaPlayer.PlayingState
    readonly property bool subtitleOn: player.activeSubtitleTrack >= 0

    // Kept current: an AudioOutput left without a device keeps the one that was default at startup.
    property MediaDevices mediaDevices: MediaDevices {}
    property MediaPlayer player: MediaPlayer {
        source: eng.vw && eng.vw.mediaOn && eng.vw.landed === eng.vw.cur && eng.vw.entry
            ? eng.vw.urlOf(eng.vw.entry.path) : ""
        videoOutput: eng.vw ? eng.vw.videoSink : null
        audioOutput: AudioOutput {
            device: eng.mediaDevices.defaultAudioOutput
            volume: eng.vw ? eng.vw.volume : 1
            muted: eng.vw ? eng.vw.muted : false
        }
        playbackRate: eng.vw ? eng.vw.rate : 1
        onMediaStatusChanged: {
            if (!eng.vw) return;
            if (mediaStatus === MediaPlayer.LoadedMedia && eng.vw.resumeMs > 0) {
                position = eng.vw.resumeMs;
                eng.vw.resumeMs = 0;
            }
            if (mediaStatus === MediaPlayer.LoadedMedia && eng.vw.wantPlay) {
                eng.vw.wantPlay = false;
                play();
            }
        }
        onPlaybackStateChanged: if (eng.vw && playbackState === MediaPlayer.PlayingState) eng.vw.played = true
        onErrorOccurred: (e, text) => { if (eng.vw) eng.vw.mediaError = text; }
    }

    function playIfReady() {
        if (player.mediaStatus === MediaPlayer.LoadedMedia || player.mediaStatus === MediaPlayer.BufferedMedia)
            player.play();
        else if (eng.vw)
            eng.vw.wantPlay = true;
    }
    function togglePlay() {
        if (playing) player.pause();
        else {
            if (player.mediaStatus === MediaPlayer.EndOfMedia) player.position = 0;
            player.play();
        }
    }
    function pause() { if (playing) player.pause(); }
    function seekTo(f) { player.position = Math.max(0, Math.min(1, f)) * duration; }
    function seekBy(ms) {
        player.position = Math.max(0, Math.min(duration, player.position + ms));
        return player.position;
    }
    function cycleSubtitles() {
        const n = player.subtitleTracks.length;
        if (n === 0) return "No subtitles";
        const next = player.activeSubtitleTrack + 1 >= n ? -1 : player.activeSubtitleTrack + 1;
        player.activeSubtitleTrack = next;
        return next < 0 ? "Subtitles off" : "Subtitles " + (player.subtitleTracks[next]?.stringValue(MediaMetaData.Language) ?? (next + 1));
    }
    function cycleAudioTrack() {
        const n = player.audioTracks.length;
        if (n < 2) return "One audio track";
        player.activeAudioTrack = (player.activeAudioTrack + 1) % n;
        return "Audio track " + (player.activeAudioTrack + 1) + " of " + n;
    }
}
