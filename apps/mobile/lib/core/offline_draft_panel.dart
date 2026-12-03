import 'package:flutter/material.dart';
import 'auth_api.dart';
import 'ui_feedback.dart';

/// A separate draft, never a cart or queued checkout. Transfer requires an
/// explicit user action and a fresh online cart revision.
class OfflineDraftPanel extends StatefulWidget {
  const OfflineDraftPanel({super.key,required this.manager,required this.token,
    required this.sessionError,required this.apply});
  final SessionManager manager;
  final String token;
  final ValueChanged<AuthFailure> sessionError;
  final Future<void> Function(List<Map<String,Object?>> items) apply;
  @override
  State<OfflineDraftPanel> createState()=>_OfflineDraftPanelState();
}
class _OfflineDraftPanelState extends State<OfflineDraftPanel>{
  CustomerOffline get store=>widget.manager.offline!;
  DraftSnapshot draft=DraftSnapshot.empty;
  bool busy=true;
  String? error;
  @override
  void initState(){super.initState();load();}
  void fail(Object e){
    if(!mounted)return;
    setState(()=>error=authMessage(e));
    if(e is AuthFailure&&e.invalidSession)widget.sessionError(e);
  }
  Future<void> load()async{
    setState((){busy=true;error=null;});
    try{
      await widget.manager.credential(widget.token);
      final value=await store.readDraft();
      if(mounted)setState(()=>draft=value);
    }catch(e){fail(e);}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> edit(int index,int quantity)async{
    if(busy||index>=draft.items.length)return;
    final next=draft.items.map((x)=>Map<String,dynamic>.of(x)).toList();
    if(quantity==0){next.removeAt(index);}else{next[index]['quantity']=quantity;}
    setState((){busy=true;error=null;});
    try{
      await widget.manager.credential(widget.token);
      final value=await store.replaceDraft(draft,next);
      if(mounted)setState(()=>draft=value);
    }catch(e){fail(e);}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> transfer()async{
    if(busy||draft.items.isEmpty)return;
    final selected=draft;
    final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Thay giỏ hàng online?'),
      content:const Text('Các mặt hàng trong giỏ hiện tại sẽ được thay bằng nháp. Máy chủ kiểm tra sản phẩm, số lượng và giá mới. Chưa tạo đơn hàng.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Hủy')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Xác nhận'))]));
    if(!mounted||confirmed!=true||busy)return;
    setState((){busy=true;error=null;});
    try{
      await widget.manager.credential(widget.token);
      final latest=await store.readDraft();
      if(latest.version!=selected.version)throw const AuthFailure('data_changed');
      await widget.apply([for(final x in selected.items){
        'productId':x['productId'],'variantId':x['variantId'],'quantity':x['quantity']}]);
      // Never silently remove changes from another tab made during transfer.
      try{
        final cleared=await store.replaceDraft(selected,[]);
        if(mounted)setState(()=>draft=cleared);
      }catch(_){
        if(mounted)tandoToast(context,'Đã cập nhật giỏ online, nhưng nháp đã thay đổi hoặc chưa xóa được.');
      }
      if(mounted){
        setState(()=>busy=false);
        tandoToast(context,'Đã chuyển nháp. Kiểm tra giá trong giỏ trước khi đặt.');
        Navigator.pop(context);
      }
    }catch(e){
      fail(e);
      if(mounted&&offlineUnavailable(e))setState(()=>error='Chưa xác nhận được giỏ online. Nháp vẫn giữ nguyên. Kiểm tra giỏ trước khi thử lại.');
    }finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:Scaffold(
    appBar:AppBar(title:const Text('Giỏ nháp offline')),
    body:ListView(padding:const EdgeInsets.all(16),children:[
      Text(store.memoryOnly?'Bộ nhớ RAM tạm thời; nháp có thể mất khi đóng trang.'
        :'Nháp lưu trên thiết bị tối đa 7 ngày, xóa khi đăng xuất. Không phải đơn hàng.'),
      const SizedBox(height:8),
      if(busy)const LinearProgressIndicator(),
      if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      TextButton.icon(onPressed:busy?null:load,icon:const Icon(Icons.refresh),label:const Text('Tải lại nháp')),
      if(!busy&&draft.items.isEmpty)const Text('Chưa có mặt hàng nháp. Chọn Lưu nháp trong Sản phẩm.'),
      for(var i=0;i<draft.items.length;i++)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(draft.items[i]['name'] as String,style:Theme.of(context).textTheme.titleMedium),
          if((draft.items[i]['variantName'] as String).isNotEmpty)Text(draft.items[i]['variantName'] as String),
          Row(children:[
            IconButton(tooltip:'Giảm nháp',onPressed:busy||(draft.items[i]['quantity'] as int)<=1?null:()=>edit(i,(draft.items[i]['quantity'] as int)-1),icon:const Icon(Icons.remove_circle_outline)),
            Text('${draft.items[i]['quantity']}'),
            IconButton(tooltip:'Tăng nháp',onPressed:busy||(draft.items[i]['quantity'] as int)>=999?null:()=>edit(i,(draft.items[i]['quantity'] as int)+1),icon:const Icon(Icons.add_circle_outline)),
            const Spacer(),IconButton(tooltip:'Xóa nháp',onPressed:busy?null:()=>edit(i,0),icon:const Icon(Icons.delete_outline)),
          ]),
        ]))),
      if(draft.items.isNotEmpty)FilledButton(onPressed:busy?null:transfer,child:const Text('Chuyển nháp vào giỏ online')),
    ])));
}
