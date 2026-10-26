import 'package:qynx_qbank/src/presentation/app_lock_gate.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Native desktop playback keeps authorization in HTTP headers, never in URLs.
class WindowsStudyMedia extends StatefulWidget {
 const WindowsStudyMedia({required this.uri,required this.headers,required this.audioOnly,this.onDiagnostic,super.key});
 final Uri uri;
 final Map<String,String> headers;
 final bool audioOnly;
 final ValueChanged<String>? onDiagnostic;
 @override State<WindowsStudyMedia> createState()=>_WindowsStudyMediaState();
}
class _WindowsStudyMediaState extends State<WindowsStudyMedia>{
 Player? _player;VideoController? _video;
 final _subscriptions=<StreamSubscription<dynamic>>[];
 Timer? _timeout;bool _failed=false,_ready=false;
 void _markReady(){if(mounted&&!_ready){_timeout?.cancel();setState(()=>_ready=true);}}
 void _changed(){if(mounted)setState((){});}
 void _fail(){if(mounted){_timeout?.cancel();setState(()=>_failed=true);}}
 @override void initState(){
  super.initState();
  try{
   final player=Player(configuration:const PlayerConfiguration(bufferSize:2*1024*1024));_player=player;
   if(!widget.audioOnly)_video=VideoController(player);
   _subscriptions.add(player.stream.error.listen((error){widget.onDiagnostic?.call('Native media: $error');}));
   _subscriptions.add(player.stream.width.listen((width){widget.onDiagnostic?.call('Width: $width');if(width!=null&&width>0)_markReady();}));
   _subscriptions.add(player.stream.audioParams.listen((params){if(widget.audioOnly&&params.format!=null)_markReady();}));
   _subscriptions.add(player.stream.duration.listen((duration){widget.onDiagnostic?.call('Duration: $duration');if(duration>Duration.zero)_markReady();}));
   _subscriptions.add(player.stream.position.listen((_){_changed();}));
   _subscriptions.add(player.stream.playing.listen((_){_changed();}));
   _timeout=Timer(const Duration(seconds:30),(){if(!_ready)_fail();});
   unawaited(player.open(Media(widget.uri.toString(),httpHeaders:widget.headers),play:false).catchError((Object _){_fail();}));
  }catch(_){_failed=true;}
 }
 @override void didChangeDependencies(){
  super.didChangeDependencies();
  if(AppLockScope.maybeOf(context)?.notifier?.locked==true){
   final player=_player;if(player!=null)unawaited(player.pause().catchError((Object _){}));
  }
 }
 @override void dispose(){
  _timeout?.cancel();
  for(final subscription in _subscriptions){unawaited(subscription.cancel());}
  final player=_player;if(player!=null)unawaited(player.dispose().catchError((Object _){}));
  super.dispose();
 }
 @override Widget build(BuildContext context){
  if(_failed||_player==null)return const Text('Media playback unavailable.');
  final player=_player!,value=player.state;
  final duration=value.duration.inMilliseconds,position=value.position.inMilliseconds;
  return Column(key:_ready?const Key('qynx-windows-media-ready'):null,children:[
   // Mount the native surface while metadata loads, as the desktop backend requires.
   if(_video!=null)AspectRatio(aspectRatio:16/9,child:Video(controller:_video!,controls:NoVideoControls,wakelock:false,pauseUponEnteringBackgroundMode:true,resumeUponEnteringForegroundMode:false)),
   if(!_ready)const LinearProgressIndicator(),
   Row(children:[
    IconButton(tooltip:value.playing?'Pause':'Play',icon:Icon(value.playing?Icons.pause:Icons.play_arrow),onPressed:!_ready?null:()=>unawaited(player.playOrPause().catchError((Object _){_fail();}))),
    Expanded(child:Slider(value:position.clamp(0,duration).toDouble(),max:duration>0?duration.toDouble():1,onChanged:!_ready||duration<=0?null:(value)=>unawaited(player.seek(Duration(milliseconds:value.toInt())).catchError((Object _){_fail();})))),
   ]),
  ]);
 }
}
