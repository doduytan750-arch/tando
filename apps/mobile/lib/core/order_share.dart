import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'catalog_panel.dart' show asText, row, rows, money;
import 'customer_actions.dart';
import 'order_presentation.dart';
import 'ordering_panel.dart' show orderStatus, orderTime;
import 'ui_feedback.dart';
import 'platform/native_channel.dart';

/// Export only business-facing snapshot fields. No audit, activation email,
/// internal IDs, access tokens, or customer history.
String orderShareText(Map<String,dynamic> order,{bool includeGps=true,bool includeCustomerIdentity=false}){
  final items=rows(order['items']);
  // Identity is needed for Admin operations, not Customer delivery exports.
  final store=includeCustomerIdentity?orderStoreName(order):'';
  final owner=includeCustomerIdentity?orderOwnerName(order):'';
  final maps=orderMapUri(order,includeGps:includeGps);
  final buf=StringBuffer()
    ..writeln('TÂN ĐÔ — ĐƠN HÀNG')
    ..writeln('Mã đơn: ${asText(order['code'])}')
    ..writeln('Ngày đặt: ${orderTime(order['createdAt'])}')
    ..writeln('Trạng thái: ${orderStatus(order['status'])}');
  if(store.isNotEmpty)buf.writeln('Cửa hàng: $store');
  if(owner.isNotEmpty)buf.writeln(store.isNotEmpty?'Chủ cửa hàng: $owner':'Khách hàng: $owner');
  buf..writeln('Người nhận: ${asText(order['recipient'])}')
    ..writeln('Điện thoại: ${asText(order['phone'])}')
    ..writeln('Địa chỉ: ${asText(order['address'])}');
  if(maps!=null)buf..writeln(includeGps&&hasGps(order)?'Google Maps:':'Google Maps (tìm theo địa chỉ):')..writeln(maps);
  buf..writeln('────────────────────────')
    ..writeln('MẶT HÀNG');
  for(var i=0;i<items.length;i++){
    final item=items[i];
    buf.writeln('${i+1}. ${asText(item['name'])} [${asText(item['sku'])}]');
    buf.writeln('    ${asText(item['quantity'])} ${asText(item['unit'])} × ${money(item['unitPriceVnd'])} = ${money(item['lineTotalVnd'])}');
  }
  buf..writeln('────────────────────────')..writeln('TỔNG CỘNG: ${money(order['totalVnd'])}');
  final invoice=order['invoice'];
  if(invoice is Map){
    final bill=row(invoice);
    buf..writeln('Thông tin xuất hóa đơn:')
      ..writeln('${asText(bill['legalName'])} · MST: ${asText(bill['taxCode'])}')
      ..writeln(asText(bill['billingAddress']))
      ..writeln('Email hóa đơn: ${asText(bill['invoiceEmail'])}');
  }
  if(asText(order['notes']).isNotEmpty)buf.writeln('Ghi chú: ${asText(order['notes'])}');
  buf.writeln('Phiếu nội dung đơn hàng, không phải hóa đơn thuế.');
  return buf.toString();
}
Future<void> showOrderShare(BuildContext context,Map<String,dynamic> order,{required bool admin}) async {
  final customer=order['customer'];
  final zalo=admin&&customer is Map?contactNumber(customer['zalo']):null;
  await showDialog<void>(context:context,builder:(_)=>_ShareDialog(order:order,zalo:zalo,admin:admin));
}
class _ShareDialog extends StatefulWidget{
  const _ShareDialog({required this.order,required this.zalo,required this.admin});
  final bool admin;
  final Map<String,dynamic> order;
  final String? zalo;
  @override
  State<_ShareDialog> createState()=>_ShareDialogState();
}
class _ShareDialogState extends State<_ShareDialog>{
  bool busy=false;
  // Keep the requested GPS-first directions, but make the exported location
  // an explicit, visible choice before any copy or file action.
  bool includeGps=true;
  String get text=>orderShareText(widget.order,includeGps:includeGps,includeCustomerIdentity:widget.admin);
  Future<void> copy()async{
    try{
      await Clipboard.setData(ClipboardData(text:text));
      if(mounted)tandoToast(context,'Đã sao chép nội dung.');
    }catch(_){if(mounted)tandoToast(context,'Không sao chép được nội dung.',error:true);}
  }
  Future<void> file(String format)async{
    if(!NativeChannel.available||busy||(format!='png'&&(!widget.admin||format!='pdf')))return;
    setState(()=>busy=true);
    try{await utilityChannel.invokeMethod<void>('shareOrder',{'text':text,'format':format});}
    catch(_){
      if(mounted){
        tandoToast(context,format=='png'?
          (widget.admin?'Không xuất được ảnh. Có thể chọn PDF hoặc sao chép text.':'Không xuất được ảnh. Hãy sao chép text.'):'Không xuất được PDF.',error:true);
      }
    }finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(
    insetPadding:const EdgeInsets.symmetric(horizontal:12,vertical:16),
    contentPadding:const EdgeInsets.fromLTRB(12,8,12,8),
    title:const Text('Chia sẻ đơn hàng'),
    content:SizedBox(width:560,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
      if(hasGps(widget.order))CheckboxListTile(
        contentPadding:EdgeInsets.zero,
        title:const Text('Kèm vị trí GPS chính xác'),
        subtitle:const Text('Người nhận có thể xem và chuyển tiếp tọa độ. Bỏ chọn để chỉ chia sẻ địa chỉ.'),
        value:includeGps,
        onChanged:busy?null:(value)=>setState(()=>includeGps=value??false),
      ),
      SelectableText(text),
      const Divider(),
      if(busy)const LinearProgressIndicator(),
      Wrap(spacing:4,runSpacing:4,children:[
        OutlinedButton.icon(onPressed:busy?null:copy,icon:const Icon(Icons.copy),label:const Text('Copy text')),
        if(NativeChannel.available)OutlinedButton.icon(onPressed:busy?null:()=>file('png'),icon:const Icon(Icons.image_outlined),label:const Text('Ảnh PNG')),
        if(NativeChannel.available&&widget.admin)OutlinedButton.icon(onPressed:busy?null:()=>file('pdf'),icon:const Icon(Icons.picture_as_pdf_outlined),label:const Text('File PDF')),
        if(NativeChannel.available&&widget.zalo!=null)OutlinedButton.icon(onPressed:busy?null:()=>openContact(context,widget.zalo!,'zalo'),
          icon:const Icon(Icons.chat_outlined),label:const Text('Mở Zalo khách')),
      ]),
    ]))),
    actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Đóng'))],
  ));
}
