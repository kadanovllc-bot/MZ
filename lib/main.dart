import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';
import 'package:office_viewer/office_viewer.dart';

final dateFormat = DateFormat('dd.MM.yyyy');
bool roundMoney=true;
String money(double value)=>NumberFormat.currency(locale:'ru_RU',symbol:'₽',decimalDigits:roundMoney?0:2).format(roundMoney?value.round():value);
double val(Object? v)=>(v as num?)?.toDouble()??0;
double parse(String s)=>double.tryParse(s.replaceAll(' ','').replaceAll(',','.'))??0;

Future<Database> openMZDatabase() async {
 final dbPath=path.join(await getDatabasesPath(),'mz.db');
 return openDatabase(dbPath,version:13,
 onUpgrade:(db,oldVersion,newVersion)async{
  if(oldVersion<2)await db.execute("ALTER TABLE orders ADD COLUMN customer TEXT NOT NULL DEFAULT ''");
  if(oldVersion<3){await db.execute("ALTER TABLE orders ADD COLUMN measurement_price REAL NOT NULL DEFAULT 0");await db.execute("ALTER TABLE orders ADD COLUMN penalty REAL NOT NULL DEFAULT 0");}
  if(oldVersion<4)await db.execute("ALTER TABLE orders ADD COLUMN advances_paid REAL NOT NULL DEFAULT 0");
  if(oldVersion<5){await db.execute("ALTER TABLE orders ADD COLUMN calculation_type TEXT NOT NULL DEFAULT 'area'");await db.execute("ALTER TABLE orders ADD COLUMN fixed_amount REAL NOT NULL DEFAULT 0");await db.execute("ALTER TABLE orders ADD COLUMN contract_amount REAL NOT NULL DEFAULT 0");await db.execute("ALTER TABLE orders ADD COLUMN percent_rate REAL NOT NULL DEFAULT 0");}
  if(oldVersion<6)await db.execute('CREATE TABLE IF NOT EXISTS financial_transactions(id INTEGER PRIMARY KEY AUTOINCREMENT,order_id INTEGER,type TEXT NOT NULL,date TEXT NOT NULL,amount REAL NOT NULL,note TEXT)');
  if(oldVersion<7){await db.execute("ALTER TABLE orders ADD COLUMN status TEXT NOT NULL DEFAULT 'created'");await db.execute('CREATE TABLE IF NOT EXISTS order_files(id INTEGER PRIMARY KEY AUTOINCREMENT,order_id INTEGER NOT NULL,name TEXT NOT NULL,mime TEXT,size INTEGER NOT NULL,data BLOB NOT NULL,added_at TEXT NOT NULL)');await db.execute('CREATE TABLE IF NOT EXISTS order_messages(id INTEGER PRIMARY KEY AUTOINCREMENT,order_id INTEGER NOT NULL,text TEXT NOT NULL,created_at TEXT NOT NULL)');}
   if(oldVersion<8){await db.execute('ALTER TABLE orders ADD COLUMN cover BLOB');await db.execute("ALTER TABLE orders ADD COLUMN cover_name TEXT NOT NULL DEFAULT ''");}
  if(oldVersion<9){await db.execute("CREATE TABLE clients(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT NOT NULL,phone TEXT NOT NULL DEFAULT '',address TEXT NOT NULL DEFAULT '',note TEXT NOT NULL DEFAULT '')");await db.execute("INSERT INTO clients(name) SELECT DISTINCT TRIM(customer) FROM orders WHERE TRIM(customer)<>''");}
  if(oldVersion<10){await db.execute('ALTER TABLE orders ADD COLUMN client_id INTEGER');await db.execute("UPDATE orders SET client_id=(SELECT id FROM clients WHERE clients.name=orders.customer COLLATE NOCASE LIMIT 1) WHERE TRIM(customer)<>''");}
  if(oldVersion<11){await db.execute("ALTER TABLE orders ADD COLUMN custom_data TEXT NOT NULL DEFAULT '{}'");await db.execute('CREATE TABLE order_template_fields(id INTEGER PRIMARY KEY AUTOINCREMENT,label TEXT NOT NULL,type TEXT NOT NULL DEFAULT \'text\',visible INTEGER NOT NULL DEFAULT 1,sort_order INTEGER NOT NULL DEFAULT 0)');}
  if(oldVersion<12){await db.execute('CREATE TABLE order_card_blocks(id INTEGER PRIMARY KEY AUTOINCREMENT,block_key TEXT NOT NULL UNIQUE,label TEXT NOT NULL,visible INTEGER NOT NULL DEFAULT 1,sort_order INTEGER NOT NULL DEFAULT 0)');await db.execute("INSERT INTO order_card_blocks(block_key,label,sort_order) VALUES('summary','Основная информация',0),('finance','Расчёт и оплата',1),('details','Дополнительная информация',2),('attachments','Файлы и сообщения',3)");}
 },
 onCreate:(db,v)async{
  await db.execute("CREATE TABLE orders(id INTEGER PRIMARY KEY AUTOINCREMENT,number TEXT,customer TEXT NOT NULL DEFAULT '',address TEXT,accepted TEXT,completed TEXT,area REAL,rate REAL,measurement_price REAL NOT NULL DEFAULT 0,penalty REAL NOT NULL DEFAULT 0,advances_paid REAL NOT NULL DEFAULT 0,note TEXT,calculation_type TEXT NOT NULL DEFAULT 'area',fixed_amount REAL NOT NULL DEFAULT 0,contract_amount REAL NOT NULL DEFAULT 0,percent_rate REAL NOT NULL DEFAULT 0,status TEXT NOT NULL DEFAULT 'created',cover BLOB,cover_name TEXT NOT NULL DEFAULT '',client_id INTEGER,custom_data TEXT NOT NULL DEFAULT '{}')");
  await db.execute('CREATE TABLE advances(id INTEGER PRIMARY KEY AUTOINCREMENT,date TEXT,amount REAL,note TEXT)');
  await db.execute('CREATE TABLE financial_transactions(id INTEGER PRIMARY KEY AUTOINCREMENT,order_id INTEGER,type TEXT NOT NULL,date TEXT NOT NULL,amount REAL NOT NULL,note TEXT)');
  await db.execute('CREATE TABLE order_files(id INTEGER PRIMARY KEY AUTOINCREMENT,order_id INTEGER NOT NULL,name TEXT NOT NULL,mime TEXT,size INTEGER NOT NULL,data BLOB NOT NULL,added_at TEXT NOT NULL)');
  await db.execute('CREATE TABLE order_messages(id INTEGER PRIMARY KEY AUTOINCREMENT,order_id INTEGER NOT NULL,text TEXT NOT NULL,created_at TEXT NOT NULL)');
  await db.execute("CREATE TABLE clients(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT NOT NULL,phone TEXT NOT NULL DEFAULT '',address TEXT NOT NULL DEFAULT '',note TEXT NOT NULL DEFAULT '')");
  await db.execute("CREATE TABLE order_template_fields(id INTEGER PRIMARY KEY AUTOINCREMENT,label TEXT NOT NULL,type TEXT NOT NULL DEFAULT 'text',visible INTEGER NOT NULL DEFAULT 1,sort_order INTEGER NOT NULL DEFAULT 0)");
  await db.execute('CREATE TABLE order_card_blocks(id INTEGER PRIMARY KEY AUTOINCREMENT,block_key TEXT NOT NULL UNIQUE,label TEXT NOT NULL,visible INTEGER NOT NULL DEFAULT 1,sort_order INTEGER NOT NULL DEFAULT 0)');
  await db.execute("INSERT INTO order_card_blocks(block_key,label,sort_order) VALUES('summary','Основная информация',0),('finance','Расчёт и оплата',1),('details','Дополнительная информация',2),('attachments','Файлы и сообщения',3)");
 });
}
double accrued(Map<String,Object?> r){
 final t=(r['calculation_type']??'area').toString();
 final work=t=='fixed'?val(r['fixed_amount']):t=='percent'?val(r['contract_amount'])*val(r['percent_rate'])/100:val(r['area'])*val(r['rate']);
 return work+val(r['measurement_price'])-val(r['penalty']);
}
double debt(Map<String,Object?> r)=>(accrued(r)-val(r['advances_paid'])).clamp(0,double.infinity);


class MZRavenling extends StatelessWidget {
 final double size; final bool sleepy;
 const MZRavenling({super.key,this.size=104,this.sleepy=false});
 @override Widget build(BuildContext context)=>SizedBox(width:size,height:size,child:CustomPaint(painter:_MZRavenPainter(sleepy:sleepy)));
}
class _MZRavenPainter extends CustomPainter {
 final bool sleepy;
 const _MZRavenPainter({required this.sleepy});
 @override void paint(Canvas canvas,Size size){
  canvas.save();canvas.scale(size.width/100,size.height/100);
  final shadow=Paint()..color=const Color(0x33000000)..maskFilter=const MaskFilter.blur(BlurStyle.normal,4);
  canvas.drawOval(const Rect.fromLTWH(17,83,66,8),shadow);
  final body=Paint()..shader=const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xff51445c),Color(0xff21172c),Color(0xff100c18)]).createShader(const Rect.fromLTWH(12,18,78,70));
  canvas.drawOval(const Rect.fromLTWH(13,25,74,63),body);
  canvas.drawOval(const Rect.fromLTWH(13,49,32,25),Paint()..color=const Color(0xff30243b));
  final tuft=Path()..moveTo(35,29)..quadraticBezierTo(24,12,35,8)..quadraticBezierTo(39,18,45,24)..quadraticBezierTo(46,10,57,7)..quadraticBezierTo(59,19,55,28)..quadraticBezierTo(67,17,75,20)..quadraticBezierTo(70,31,62,35)..close();
  canvas.drawPath(tuft,Paint()..color=const Color(0xff62516c));
  canvas.drawOval(const Rect.fromLTWH(24,24,55,43),Paint()..color=const Color(0xff34283f));
  if(sleepy){
   final p=Paint()..color=const Color(0xffe6dce9)..style=PaintingStyle.stroke..strokeWidth=2.5..strokeCap=StrokeCap.round;
   canvas.drawArc(const Rect.fromLTWH(39,39,13,8),.15,2.8,false,p);canvas.drawArc(const Rect.fromLTWH(59,39,13,8),.15,2.8,false,p);
  }else{
   canvas.drawCircle(const Offset(47,44),10,Paint()..color=const Color(0xff17111e));canvas.drawCircle(const Offset(66,43),10,Paint()..color=const Color(0xff17111e));
   canvas.drawCircle(const Offset(48,44),7.2,Paint()..color=const Color(0xffffc84d));canvas.drawCircle(const Offset(67,43),7.2,Paint()..color=const Color(0xffffc84d));
   canvas.drawCircle(const Offset(49,44),3.7,Paint()..color=const Color(0xff17121b));canvas.drawCircle(const Offset(68,43),3.7,Paint()..color=const Color(0xff17121b));
   canvas.drawCircle(const Offset(46,41),1.8,Paint()..color=Colors.white);canvas.drawCircle(const Offset(65,40),1.8,Paint()..color=Colors.white);
  }
  final beak=Path()..moveTo(49,49)..quadraticBezierTo(58,46,68,51)..lineTo(58,61)..quadraticBezierTo(53,57,49,49)..close();
  canvas.drawPath(beak,Paint()..shader=const LinearGradient(colors:[Color(0xffffd66b),Color(0xffe78a35)]).createShader(const Rect.fromLTWH(48,49,17,13)));
  final feet=Paint()..color=const Color(0xffe6a044)..strokeWidth=3..strokeCap=StrokeCap.round;
  canvas.drawLine(const Offset(42,83),const Offset(38,91),feet);canvas.drawLine(const Offset(38,91),const Offset(32,92),feet);canvas.drawLine(const Offset(38,91),const Offset(42,94),feet);
  canvas.drawLine(const Offset(65,83),const Offset(68,91),feet);canvas.drawLine(const Offset(68,91),const Offset(63,94),feet);canvas.drawLine(const Offset(68,91),const Offset(75,92),feet);
  canvas.restore();
 }
 @override bool shouldRepaint(covariant _MZRavenPainter old)=>old.sleepy!=sleepy;
}

void main()=>runApp(const MZApp());
class MZApp extends StatefulWidget{const MZApp({super.key});@override State<MZApp> createState()=>_MZAppState();}
class MZThemePreset {
 final String id,name,description;
 final bool dark;
 final int background,surface,accent,foreground,muted,border;
 const MZThemePreset(this.id,this.name,this.description,this.dark,this.background,this.surface,this.accent,this.foreground,this.muted,this.border);
}
const mzThemes=<MZThemePreset>[
 MZThemePreset('minimal','Minimal','Светлый минимализм',false,0xfff4f5f2,0xffffffff,0xff56847d,0xff202725,0xff78817d,0xffe3e7e2),
 MZThemePreset('graphite','Graphite','Спокойный графитовый интерфейс',true,0xff171b1e,0xff242a2e,0xff91aaa3,0xfff0f3f1,0xffa4afaa,0xff343c40),
 MZThemePreset('light','Light','Чистая светлая тема',false,0xfff5f7fb,0xffffffff,0xff5277d5,0xff202638,0xff778197,0xffe4e9f2),
 MZThemePreset('plum','MZ · Эталон','Фирменный сливовый стиль с NULLb!rd',true,0xff100719,0xff21112f,0xffec16c8,0xfffbf4ff,0xffc7b5d3,0xff48245b),
 MZThemePreset('nature','Nature','Мягкие природные оттенки',false,0xfff1f4ec,0xffffffff,0xff66865a,0xff263024,0xff788572,0xffe1e8dc),
 MZThemePreset('ocean','Ocean','Прохладная морская палитра',false,0xffedf4f6,0xffffffff,0xff347f9c,0xff20343c,0xff71858c,0xffdce8ec),
];
class _MZAppState extends State<MZApp>{
 String themeId='plum'; int accent=0xffec16c8; double scale=1.0;
 MZThemePreset get preset=>mzThemes.firstWhere((t)=>t.id==themeId,orElse:()=>mzThemes.first);
 @override void initState(){super.initState();load();}
 Future<void> load()async{
  final p=await SharedPreferences.getInstance();roundMoney=p.getBool('roundMoney')??true;
  final storedTheme=p.getString('mz_theme_id');
  final savedTheme=storedTheme==null||storedTheme=='minimal'?'plum':storedTheme;
  final selected=mzThemes.firstWhere((t)=>t.id==savedTheme,orElse:()=>mzThemes.firstWhere((t)=>t.id=='plum'));
  final savedAccent=p.getInt('accent')??selected.accent;
  if(mounted)setState(() { themeId=selected.id; accent=savedAccent; scale=(p.getDouble('uiScale')??1.0).clamp(.6,1.0).toDouble(); });
 }
 Future<void> settings(String id,int c,double s)async{
  final p=await SharedPreferences.getInstance();final selected=mzThemes.firstWhere((t)=>t.id==id,orElse:()=>mzThemes.first);
  await p.setString('mz_theme_id',selected.id);await p.setInt('accent',c);
  final normalized=s.clamp(.6,1.0).toDouble();await p.setDouble('uiScale',normalized);
  if(mounted)setState(() { themeId=selected.id; accent=c; scale=normalized; });
 }
 ThemeData buildTheme(MZThemePreset p){
  final a=Color(accent),bg=Color(p.background),surface=Color(p.surface),fg=Color(p.foreground),muted=Color(p.muted),border=Color(p.border);
  final brightness=p.dark?Brightness.dark:Brightness.light;
  final scheme=ColorScheme.fromSeed(seedColor:a,brightness:brightness).copyWith(primary:a,onPrimary:p.dark?const Color(0xff17121a):Colors.white,surface:surface,onSurface:fg,outlineVariant:border,secondary:a,tertiary:muted);
  final density=((scale-1)*3.2);
  return ThemeData(useMaterial3:true,brightness:brightness,colorScheme:scheme,scaffoldBackgroundColor:bg,canvasColor:bg,cardColor:surface,
   visualDensity:VisualDensity(horizontal:density,vertical:density),
   iconTheme:IconThemeData(size:24*scale,color:fg),
   appBarTheme:AppBarTheme(toolbarHeight:56*scale,backgroundColor:bg,foregroundColor:fg,elevation:0, surfaceTintColor:Colors.transparent),
   cardTheme:CardThemeData(color:surface,elevation:0,margin:const EdgeInsets.symmetric(vertical:6),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(18),side:BorderSide(color:border.withOpacity(.8)))),
   dividerTheme:DividerThemeData(color:border,thickness:1),
   textTheme:ThemeData(brightness:brightness).textTheme.apply(bodyColor:fg,displayColor:fg),
   listTileTheme:ListTileThemeData(iconColor:muted,textColor:fg,minVerticalPadding:4*scale,dense:scale<.85),
   inputDecorationTheme:InputDecorationTheme(isDense:scale<.85,filled:true,fillColor:p.dark?surface.withOpacity(.72):bg,border:OutlineInputBorder(borderRadius:BorderRadius.circular(13),borderSide:BorderSide(color:border)),enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(13),borderSide:BorderSide(color:border)),contentPadding:EdgeInsets.symmetric(horizontal:12*scale,vertical:14*scale)),
   filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(backgroundColor:a,foregroundColor:scheme.onPrimary,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14)),padding:EdgeInsets.symmetric(horizontal:18*scale,vertical:13*scale))),
   floatingActionButtonTheme:FloatingActionButtonThemeData(backgroundColor:a,foregroundColor:scheme.onPrimary),
   switchTheme:SwitchThemeData(thumbColor:WidgetStateProperty.resolveWith((states)=>states.contains(WidgetState.selected)?a:null),trackColor:WidgetStateProperty.resolveWith((states)=>states.contains(WidgetState.selected)?a.withOpacity(.35):null)),
   sliderTheme:SliderThemeData(activeTrackColor:a,thumbColor:a,inactiveTrackColor:a.withOpacity(.22)),
   checkboxTheme:CheckboxThemeData(fillColor:WidgetStateProperty.resolveWith((states)=>states.contains(WidgetState.selected)?a:null)),
   radioTheme:RadioThemeData(fillColor:WidgetStateProperty.resolveWith((states)=>states.contains(WidgetState.selected)?a:null)),
   progressIndicatorTheme:ProgressIndicatorThemeData(color:a),
   navigationBarTheme:NavigationBarThemeData(indicatorColor:a.withOpacity(.16),backgroundColor:surface, elevation:0),
   snackBarTheme:SnackBarThemeData(backgroundColor:surface,contentTextStyle:TextStyle(color:fg)),
  );
 }
 @override Widget build(BuildContext context)=>MaterialApp(title:'MZ',debugShowCheckedModeBanner:false,theme:buildTheme(preset),themeMode:ThemeMode.light,
  builder:(c,child){final m=MediaQuery.of(c);return MediaQuery(data:m.copyWith(textScaler:TextScaler.linear(scale.clamp(.6,1.0).toDouble())),child:child??const SizedBox());},
  home:MZHome(themeId:themeId,accent:accent,scale:scale,onSettings:settings));
}
class MZHome extends StatefulWidget{
 final String themeId;final int accent;final double scale;final Future<void> Function(String,int,double) onSettings;
 const MZHome({super.key,required this.themeId,required this.accent,required this.scale,required this.onSettings});
 @override State<MZHome> createState()=>_MZHomeState();
}
class _MZHomeState extends State<MZHome>{
 Widget mascotHeader(String title,{bool sleeping=false})=>SizedBox(
  height:104,
  child:Stack(alignment:Alignment.centerLeft,children:[
   Positioned.fill(child:DecoratedBox(decoration:BoxDecoration(
    borderRadius:BorderRadius.circular(20),
    gradient:LinearGradient(begin:Alignment.centerLeft,end:Alignment.centerRight,colors:[
     Theme.of(context).scaffoldBackgroundColor,
     const Color(0xff321044),
     const Color(0xff1b0d28),
    ]),
   ))),
   Padding(padding:const EdgeInsets.only(left:4,right:116),child:Text(title,
    maxLines:1,overflow:TextOverflow.ellipsis,
    style:Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight:FontWeight.w800,color:const Color(0xfffbf4ff)))),
   Positioned(right:0,top:0,bottom:0,width:142,child:Align(
    alignment:Alignment.centerRight,
    child:MZRavenling(size:142,sleepy:sleeping),
   )),
  ]),
 );

 int tab=0;int orderFilter=0;List<Map<String,Object?>> orders=[],transactions=[],clients=[],allFiles=[],allMessages=[]; Map<String,bool> reportWidgets={'kpi_orders':true,'funnel':true,'money':true,'monthly':true,'clients':true}; Map<String,bool> financeWidgets={'balance':true,'receivables':true,'transactions':true,'accruals':true}; Map<String,Map<String,Object?>> reportConfig={},financeConfig={};
 Map<String,bool> cardVisibility={'customer':true,'address':true,'accepted':true,'status':true,'note':false};
 @override void initState(){super.initState();loadCardVisibility();loadBuilderSettings();refresh();}
 Future<void> loadBuilderSettings()async{final p=await SharedPreferences.getInstance();for(final entry in [('mz_builder_reports_v1',reportWidgets,reportConfig),('mz_builder_finance_v1',financeWidgets,financeConfig)]){final raw=p.getString(entry.$1);if(raw==null)continue;try{for(final key in entry.$2.keys.toList()){entry.$2[key]=false;}final list=(jsonDecode(raw) as List).cast<Map>();entry.$3.clear();for(var i=0;i<list.length;i++){final row=list[i];final id=row['id']?.toString();if(id!=null&&entry.$2.containsKey(id)){entry.$2[id]=row['enabled']==true;final config=Map<String,Object?>.from(row);config['sort_order']=i;entry.$3[id]=config;}}}catch(_){}}if(mounted)setState((){});} String workspaceTitle(String kind,String id,String fallback){final config=(kind=='reports'?reportConfig:financeConfig)[id];final title=(config?['title']??'').toString().trim();return title.isEmpty?fallback:title;}
 Future<void> openWorkspaceBuilder(String kind)async{await Navigator.push(context,MaterialPageRoute(builder:(_)=>MZWorkspaceBuilder(kind:kind)));await loadBuilderSettings();}
 Future<void> loadCardVisibility()async{final p=await SharedPreferences.getInstance();final raw=p.getString('orderListVisibility');if(raw!=null){try{final m=jsonDecode(raw) as Map<String,dynamic>;cardVisibility={for(final k in ['customer','address','accepted','status','note'])k:(m[k] as bool? ?? cardVisibility[k]!)};}catch(_){}}if(mounted)setState((){});}
 Future<void> configureOrderList()async{final p=await SharedPreferences.getInstance();final keys={'customer':'Заказчик','address':'Адрес','accepted':'Дата принятия','status':'Статус','note':'Комментарий'};final temp=Map<String,bool>.from(cardVisibility);final result=await showDialog<bool>(context:context,builder:(c)=>StatefulBuilder(builder:(c,setD)=>AlertDialog(title:const Text('Видимость в списке заказов'),content:Column(mainAxisSize:MainAxisSize.min,children:keys.entries.map((e)=>CheckboxListTile(contentPadding:EdgeInsets.zero,title:Text(e.value),value:temp[e.key]??false,onChanged:(v)=>setD(()=>temp[e.key]=v??false))).toList()),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Сохранить'))])));if(result==true){await p.setString('orderListVisibility',jsonEncode(temp));if(mounted)setState(()=>cardVisibility=temp);}}
 Future<void> refresh()async{final db=await openMZDatabase();final rawOrders=await db.query('orders',orderBy:'id DESC');final t=await db.query('financial_transactions',orderBy:'id DESC');final cl=await db.query('clients',orderBy:'name COLLATE NOCASE');final clientById=<Object?,Map<String,Object?>>{for(final client in cl)client['id']:client};final o=rawOrders.map((row){final item=Map<String,Object?>.from(row);final linked=clientById[item['client_id']];if(linked!=null){if((item['customer']??'').toString().trim().isEmpty)item['customer']=linked['name'];if((item['address']??'').toString().trim().isEmpty)item['address']=linked['address'];}return item;}).toList();final fs=await db.query('order_files',orderBy:'id DESC');final ms=await db.query('order_messages',orderBy:'id DESC');if(mounted)setState((){orders=o;transactions=t;clients=cl;allFiles=fs;allMessages=ms;});}
 Future<void> editClient([Map<String,Object?>? row])async{final name=TextEditingController(text:'${row?['name']??''}'),phone=TextEditingController(text:'${row?['phone']??''}'),address=TextEditingController(text:'${row?['address']??''}'),note=TextEditingController(text:'${row?['note']??''}');final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text(row==null?'Новый клиент':'Изменить клиента'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:name,decoration:const InputDecoration(labelText:'Имя / название')),TextField(controller:phone,keyboardType:TextInputType.phone,decoration:const InputDecoration(labelText:'Телефон')),TextField(controller:address,decoration:const InputDecoration(labelText:'Адрес')),TextField(controller:note,decoration:const InputDecoration(labelText:'Комментарий'))])),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Сохранить'))]));if(ok==true&&name.text.trim().isNotEmpty){final db=await openMZDatabase();final data={'name':name.text.trim(),'phone':phone.text.trim(),'address':address.text.trim(),'note':note.text.trim()};if(row==null){await db.insert('clients',data);}else{final clientId=row['id'];await db.transaction((txn)async{await txn.update('clients',data,where:'id=?',whereArgs:[clientId]);await txn.update('orders',{'customer':name.text.trim()},where:'client_id=?',whereArgs:[clientId]);});}await refresh();}name.dispose();phone.dispose();address.dispose();note.dispose();}
 Future<void> deleteClient(Map<String,Object?> client)async{
  final id=client['id'] as int;
  final name=(client['name']??'').toString();
  final linked=orders.where((r)=>r['client_id']==id).length;
  final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
   title:const Text('Удалить клиента?'),
   content:Text(linked==0?'Клиент «$name» будет удалён из справочника.':'Клиент «$name» будет удалён из справочника. Заказы сохранятся, а связь с клиентом будет снята.'),
   actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Удалить'))],
  ));
  if(yes!=true)return;
  final db=await openMZDatabase();
  await db.transaction((txn)async{
   await txn.update('orders',{'client_id':null},where:'client_id=?',whereArgs:[id]);
   await txn.delete('clients',where:'id=?',whereArgs:[id]);
  });
  await refresh();
 }
 Future<void> editOrder([Map<String,Object?>? row])async{final ok=await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>OrderForm(order:row)));if(ok==true)refresh();}
 Future<void> openOrderCardSettings()async{await Navigator.push(context,MaterialPageRoute(builder:(_)=>const OrderTemplateSettings()));}
 Future<void> openOrderDetails(Map<String,Object?> row)async{await Navigator.push(context,MaterialPageRoute(builder:(_)=>OrderDetails(order:row)));refresh();}
 void msg(String s)=>ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));
 Future<void> globalSearch()async{final q=TextEditingController();await showSearch(context:context,delegate:MZSearchDelegate(orders:orders,clients:clients,transactions:transactions,files:allFiles,messages:allMessages,onOrder:openOrderDetails,onClient:editClient));q.dispose();}
 Future<void> addOperation()async{
  int? selected=orders.isNotEmpty?orders.first['id'] as int?:null;
  String type='payment';
  final amount=TextEditingController(),note=TextEditingController();
  final ok=await showDialog<bool>(context:context,builder:(c)=>StatefulBuilder(builder:(c,setD)=>AlertDialog(title:const Text('Новая операция'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
   LayoutBuilder(builder:(context,constraints)=>constraints.maxWidth<390?DropdownButtonFormField<String>(value:type,decoration:const InputDecoration(labelText:'Тип операции'),items:const[DropdownMenuItem(value:'payment',child:Text('Поступление')),DropdownMenuItem(value:'expense',child:Text('Выплата'))],onChanged:(v)=>setD(()=>type=v??'payment')):SegmentedButton<String>(segments:const[ButtonSegment(value:'payment',label:Text('Поступление')),ButtonSegment(value:'expense',label:Text('Выплата'))],selected:{type},onSelectionChanged:(v)=>setD(()=>type=v.first))),
   if(type=='payment'&&orders.isNotEmpty)DropdownButtonFormField<int>(isExpanded:true,value:selected,decoration:const InputDecoration(labelText:'Заказ'),items:orders.map((r)=>DropdownMenuItem(value:r['id'] as int,child:Text('№${r['number']} · ${r['customer']}',maxLines:1,overflow:TextOverflow.ellipsis))).toList(),onChanged:(v)=>setD(()=>selected=v)),
   if(type=='payment'&&orders.isEmpty)const Padding(padding:EdgeInsets.only(top:8),child:Text('Для поступления необходимо сначала создать заказ.',style:TextStyle(color:Colors.orange))),
   TextField(controller:amount,keyboardType:const TextInputType.numberWithOptions(decimal:true),onTap:(){amount.selection=TextSelection(baseOffset:0,extentOffset:amount.text.length);},decoration:const InputDecoration(labelText:'Сумма, ₽')),
   TextField(controller:note,decoration:const InputDecoration(labelText:'Комментарий')),
  ])),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Сохранить'))])));
  final n=parse(amount.text);
  if(ok==true&&n>0&&(type!='payment'||selected!=null)){
   final db=await openMZDatabase();
   await db.transaction((txn)async{
    if(type=='payment'&&selected!=null){
     final rows=await txn.query('orders',columns:['advances_paid'],where:'id=?',whereArgs:[selected],limit:1);
     if(rows.isEmpty)throw StateError('Заказ не найден');
     await txn.update('orders',{'advances_paid':val(rows.first['advances_paid'])+n},where:'id=?',whereArgs:[selected]);
    }
    await txn.insert('financial_transactions',{'order_id':type=='payment'?selected:null,'type':type,'date':dateFormat.format(DateTime.now()),'amount':n,'note':note.text.trim()});
   });
   await refresh();
  }else if(ok==true&&n>0&&type=='payment'&&selected==null){
   msg('Выберите заказ для поступления');
  }
  amount.dispose();note.dispose();
 }
 Future<void> editOperation(Map<String,Object?> operation)async{
  final amount=TextEditingController(text:val(operation['amount']).toString());
  final note=TextEditingController(text:(operation['note']??'').toString());
  String type=(operation['type']??'payment').toString();
  int? selected=operation['order_id'] as int?;
  if(selected==null&&orders.isNotEmpty&&type=='payment')selected=orders.first['id'] as int?;
  final ok=await showDialog<bool>(context:context,builder:(c)=>StatefulBuilder(builder:(c,setD)=>AlertDialog(title:const Text('Операция'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
   DropdownButtonFormField<String>(value:type,decoration:const InputDecoration(labelText:'Тип операции'),items:const[DropdownMenuItem(value:'payment',child:Text('Поступление')),DropdownMenuItem(value:'expense',child:Text('Выплата'))],onChanged:(v)=>setD(()=>type=v??'payment')),
   if(type=='payment')DropdownButtonFormField<int>(isExpanded:true,value:selected,decoration:const InputDecoration(labelText:'Заказ'),items:orders.map((r)=>DropdownMenuItem(value:r['id'] as int,child:Text('№${r['number']} · ${r['customer']}',maxLines:1,overflow:TextOverflow.ellipsis))).toList(),onChanged:(v)=>setD(()=>selected=v)),
   TextField(controller:amount,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Сумма, ₽')),
   TextField(controller:note,decoration:const InputDecoration(labelText:'Комментарий'),maxLines:2),
  ])),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Сохранить'))])));
  final n=parse(amount.text);
  if(ok==true&&n>0&&(type!='payment'||selected!=null)){
   final db=await openMZDatabase();
   await db.transaction((txn)async{
    Future<void> adjustOrder(int id,double delta)async{
     final rows=await txn.query('orders',columns:['advances_paid'],where:'id=?',whereArgs:[id],limit:1);
     if(rows.isEmpty)return;
     final current=val(rows.first['advances_paid']);
     final next=(current+delta).clamp(0.0,double.infinity).toDouble();
     await txn.update('orders',{'advances_paid':next},where:'id=?',whereArgs:[id]);
    }
    final oldType=(operation['type']??'').toString();
    final oldOrder=operation['order_id'] as int?;
    final oldAmount=val(operation['amount']);
    if(oldType=='payment'&&oldOrder!=null)await adjustOrder(oldOrder,-oldAmount);
    if(type=='payment'&&selected!=null)await adjustOrder(selected!,n);
    await txn.update('financial_transactions',{'order_id':type=='payment'?selected:null,'type':type,'amount':n,'note':note.text.trim()},where:'id=?',whereArgs:[operation['id']]);
   });
   await refresh();
  }
  amount.dispose();note.dispose();
 }
 Future<void> deleteOperation(Map<String,Object?> operation)async{
  final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Удалить операцию?'),content:const Text('Операция будет удалена из истории. Связанная сумма оплаты заказа также будет пересчитана.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Удалить'))]));
  if(yes==true){
   final db=await openMZDatabase();
   await db.transaction((txn)async{
    if(operation['type']=='payment'&&operation['order_id']!=null){
     final id=operation['order_id'] as int;
     final rows=await txn.query('orders',columns:['advances_paid'],where:'id=?',whereArgs:[id],limit:1);
     if(rows.isNotEmpty){
      final next=(val(rows.first['advances_paid'])-val(operation['amount'])).clamp(0.0,double.infinity).toDouble();
      await txn.update('orders',{'advances_paid':next},where:'id=?',whereArgs:[id]);
     }
    }
    await txn.delete('financial_transactions',where:'id=?',whereArgs:[operation['id']]);
   });
   await refresh();
  }
 }
 Widget cardMetric(String title,double amount,IconData icon,{Color color=const Color(0xff168df5)})=>Card(child:ListTile(leading:CircleAvatar(backgroundColor:color.withOpacity(.16),child:Icon(icon,color:color)),title:Text(title),subtitle:Text(money(amount),style:Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.bold))));
 Widget ordersPage(){
   final working=orders.where((r)=>['created','unprocessed','work'].contains(r['status']??'work')).length;
   final completed=orders.where((r)=>r['status']=='done').length;
   final recent=orders.take(3).toList();
   Widget counter(String title,int count,IconData icon,Color color,int filter){
    return Expanded(child:Material(color:Colors.transparent,child:InkWell(
     borderRadius:BorderRadius.circular(17),
     onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>OrderStageListPage(title:title,statuses:filter==0?const ['created','unprocessed','work']:const ['done'],orders:orders,onOpen:openOrderDetails,onEdit:editOrder,onSettings:openOrderCardSettings))),
     child:Container(height:92,padding:const EdgeInsets.all(13),decoration:BoxDecoration(
      gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[color.withOpacity(.25),Theme.of(context).cardColor]),
      borderRadius:BorderRadius.circular(17),border:Border.all(color:color.withOpacity(.32))),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,children:[
       Row(children:[Icon(icon,color:color,size:19),const SizedBox(width:7),Expanded(child:Text(title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w700,fontSize:13)))]),
       const SizedBox(height:6),Text('$count',style:Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight:FontWeight.w800,height:1.0)),
      ]),
     ),
    )));
   }
   return ListView(padding:const EdgeInsets.fromLTRB(14,8,14,18),children:[
    Row(crossAxisAlignment:CrossAxisAlignment.center,children:[
     const MZRavenling(size:82),
     const SizedBox(width:10),
     Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('MZ',style:Theme.of(context).textTheme.headlineLarge?.copyWith(fontWeight:FontWeight.w900,letterSpacing:-1.2)),
      Text('Ваш бизнес под контролем',style:Theme.of(context).textTheme.bodySmall?.copyWith(color:Theme.of(context).colorScheme.onSurface.withOpacity(.72))),
     ])),
     IconButton(tooltip:'Поиск',onPressed:globalSearch,icon:const Icon(Icons.search_rounded)),
     IconButton(tooltip:'Настройки',onPressed:()=>setState(()=>tab=4),icon:const Icon(Icons.settings_outlined)),
    ]),
    const SizedBox(height:12),
    Row(children:[
     counter('В работе',working,Icons.folder_open_rounded,const Color(0xffe316c7),0),
     const SizedBox(width:10),
     counter('Выполнено',completed,Icons.check_circle_rounded,const Color(0xff25c978),1),
    ]),
    const SizedBox(height:20),
    Row(children:[
     Expanded(child:Text('Последние заказы',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w800))),
     TextButton(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>OrderStageListPage(title:'Все заказы',statuses:const ['created','unprocessed','work','done'],orders:orders,onOpen:openOrderDetails,onEdit:editOrder,onSettings:openOrderCardSettings))),child:Row(children:[const Text('Все'),const SizedBox(width:4),Icon(Icons.arrow_forward_rounded,size:17,color:Theme.of(context).colorScheme.primary)])),
    ]),
    if(recent.isEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:28),child:Column(children:[
     const MZRavenling(size:148,sleepy:true),const SizedBox(height:8),
     Text('Пока нет заказов',style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w700)),
     const SizedBox(height:4),Text('Создайте первый заказ — воронёнок поможет следить за работой.',textAlign:TextAlign.center,style:Theme.of(context).textTheme.bodySmall),
    ])),
    ...recent.map((r){
     final st=(r['status']??'work').toString();
     final done=st=='done';
     final color=done?const Color(0xff25c978):const Color(0xffd91bc0);
     final status={'created':'Создан','unprocessed':'Не обработан','work':'В работе','done':'Выполнен','cancelled':'Отменён'}[st]??'В работе';
     return Card(child:InkWell(borderRadius:BorderRadius.circular(16),onTap:()=>openOrderDetails(r),child:Padding(padding:const EdgeInsets.all(9),child:Row(children:[
      Container(width:66,height:66,decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(12),image:r['cover']==null?null:DecorationImage(image:MemoryImage(r['cover'] as Uint8List),fit:BoxFit.cover)),child:r['cover']==null?const MZRavenling(size:54):null),
      const SizedBox(width:11),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
       Text('№${r['number']??''}',style:const TextStyle(fontWeight:FontWeight.w800,fontSize:14)),
       if((r['address']??'').toString().isNotEmpty)Padding(padding:const EdgeInsets.only(top:3),child:Text(r['address'].toString(),maxLines:1,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.bodySmall)),
       if((r['accepted']??'').toString().isNotEmpty)Padding(padding:const EdgeInsets.only(top:2),child:Text(r['accepted'].toString(),style:Theme.of(context).textTheme.bodySmall)),
      ])),
      const SizedBox(width:7),
      Container(padding:const EdgeInsets.symmetric(horizontal:9,vertical:6),decoration:BoxDecoration(color:color.withOpacity(.17),borderRadius:BorderRadius.circular(18)),child:Text(status,style:TextStyle(color:color,fontSize:10,fontWeight:FontWeight.w700))),
     ]))));
    }),
    const SizedBox(height:12),
    Align(alignment:Alignment.center,child:Text('NULLb!rd · MZ',style:Theme.of(context).textTheme.labelSmall?.copyWith(letterSpacing:1.4,color:Theme.of(context).colorScheme.onSurface.withOpacity(.48)))),
   ]);
  }
  Widget _funnelStage(String title,int count,int total,Color color){final ratio=total==0?0.0:count/total;return Card(child:Padding(padding:const EdgeInsets.symmetric(horizontal:14,vertical:10),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[Expanded(child:Text(title)),Text('$count из $total',style:TextStyle(fontWeight:FontWeight.bold,color:color))]),const SizedBox(height:7),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(value:ratio,minHeight:7,backgroundColor:color.withOpacity(.12),color:color))])));}
  Widget reportsPage(){
  final now=DateTime.now();final monthKey=DateFormat('yyyy-MM').format(now);
  final accruedTotal=orders.fold<double>(0,(s,r)=>s+accrued(r));
  final paidTotal=orders.fold<double>(0,(s,r)=>s+val(r['advances_paid']));
  final debtTotal=orders.fold<double>(0,(s,r)=>s+debt(r));
  final incoming=transactions.where((r)=>r['type']=='payment').fold<double>(0,(s,r)=>s+val(r['amount']));
  final outgoing=transactions.where((r)=>r['type']=='expense').fold<double>(0,(s,r)=>s+val(r['amount']));
  final monthOrders=orders.where((r)=>(r['accepted']??'').toString().length>=10 && (r['accepted'] as String).substring(6,10)+'-'+(r['accepted'] as String).substring(3,5)==monthKey).toList();
  final monthly=<String,Map<String,double>>{};
  for(final r in orders){final d=(r['accepted']??'').toString();if(d.length<10)continue;final key=d.substring(6,10)+'-'+d.substring(3,5);monthly.putIfAbsent(key,()=>{'orders':0,'accrued':0,'paid':0,'debt':0});monthly[key]!['orders']=(monthly[key]!['orders']??0)+1;monthly[key]!['accrued']=(monthly[key]!['accrued']??0)+accrued(r);monthly[key]!['paid']=(monthly[key]!['paid']??0)+val(r['advances_paid']);monthly[key]!['debt']=(monthly[key]!['debt']??0)+debt(r);}
  final byClient=<String,List<Map<String,Object?>>>{};for(final r in orders){final rawName=(r['customer']??'').toString().trim();final linked=clients.where((cl)=>cl['id'].toString()==r['client_id']?.toString()).toList();final linkedName=linked.isEmpty?'':(linked.first['name']??'').toString().trim();final name=rawName.isNotEmpty?rawName:(linkedName.isNotEmpty?linkedName:'Без заказчика');final groupKey=linked.isNotEmpty?'id:${linked.first['id']}':'name:$name';byClient.putIfAbsent(groupKey,()=>[]).add(r);}
  Map<String,Object?>? reportClient(String key){if(key.startsWith('id:')){final id=key.substring(3);for(final cl in clients){if(cl['id'].toString()==id)return cl;}return null;}final name=key.startsWith('name:')?key.substring(5):key;for(final cl in clients){if((cl['name']??'').toString().trim()==name)return cl;}return null;}
  String reportClientName(String key){final client=reportClient(key);if(client!=null)return (client['name']??'Клиент').toString();return key.startsWith('name:')?key.substring(5):key;}
  Widget metric(String title,double value,IconData icon,Color color)=>Card(child:LayoutBuilder(builder:(context,constraints){final compact=constraints.maxWidth<360;return Padding(padding:EdgeInsets.symmetric(horizontal:compact?12:16,vertical:compact?10:12),child:Row(children:[CircleAvatar(radius:compact?17:20,backgroundColor:color.withOpacity(.14),child:Icon(icon,color:color,size:compact?18:22)),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,maxLines:2,overflow:TextOverflow.ellipsis),if(compact)Padding(padding:const EdgeInsets.only(top:3),child:Text(money(value),style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.bold)))])),if(!compact)const SizedBox(width:8),if(!compact)Flexible(child:Text(money(value),maxLines:1,overflow:TextOverflow.ellipsis,textAlign:TextAlign.end,style:const TextStyle(fontWeight:FontWeight.bold)))]));}));
  final sections=<String,Widget>{
   'kpi_orders':Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(workspaceTitle('reports','kpi_orders','Общая сводка'),style:Theme.of(context).textTheme.titleLarge),LayoutBuilder(builder:(context,constraints){final columns=constraints.maxWidth>=520?2:1;final itemWidth=(constraints.maxWidth-(columns-1)*8)/columns;return Wrap(spacing:8,runSpacing:8,children:[SizedBox(width:itemWidth,child:Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('Всего заказов'),Text('${orders.length}',style:Theme.of(context).textTheme.headlineMedium)])))),SizedBox(width:itemWidth,child:Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('За текущий месяц'),Text('${monthOrders.length}',style:Theme.of(context).textTheme.headlineMedium)]))))]);})]),
   'money':Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(workspaceTitle('reports','money','Финансовые показатели'),style:Theme.of(context).textTheme.titleLarge),metric('Начислено по заказам',accruedTotal,Icons.calculate_outlined,Colors.blue),metric('Получено от заказчиков',paidTotal,Icons.south_west,Colors.green),metric('Остаток задолженности',debtTotal,Icons.hourglass_bottom,Colors.orange),metric('Фактические поступления',incoming,Icons.account_balance,Colors.teal),metric('Выплачено',outgoing,Icons.north_east,Colors.deepOrange),metric('Чистый денежный поток',incoming-outgoing,Icons.swap_vert,Colors.cyan)]),
   'funnel':Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(workspaceTitle('reports','funnel','Воронка заказов'),style:Theme.of(context).textTheme.titleLarge),_funnelStage('Создано',orders.where((r)=>r['status']=='created').length,orders.length,Colors.blueGrey),_funnelStage('Не обработано',orders.where((r)=>r['status']=='unprocessed').length,orders.length,Colors.orange),_funnelStage('В работе',orders.where((r)=>r['status']=='work').length,orders.length,Colors.blue),_funnelStage('Выполнено',orders.where((r)=>r['status']=='done').length,orders.length,Colors.green),_funnelStage('Отменено',orders.where((r)=>r['status']=='cancelled').length,orders.length,Colors.red),Card(child:ListTile(title:const Text('Конверсия в выполнение'),trailing:Text(orders.isEmpty?'—':'${(orders.where((r)=>r['status']=='done').length/orders.length*100).toStringAsFixed(1)}%',style:const TextStyle(fontWeight:FontWeight.bold))))]),
   'monthly':Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(workspaceTitle('reports','monthly','По месяцам'),style:Theme.of(context).textTheme.titleLarge),if(monthly.isEmpty)const ListTile(title:Text('Нет данных по месяцам')),...((monthly.entries.toList()..sort((a,b)=>b.key.compareTo(a.key))).map((e){final p=e.key.split('-');final title='${p[1]}.${p[0]}';return Card(child:ExpansionTile(title:Text(title),subtitle:Text('${e.value['orders']!.round()} заказов · начислено ${money((e.value['accrued'] as num?)?.toDouble()??0)}'),children:[ListTile(title:const Text('Получено'),trailing:Text(money((e.value['paid'] as num?)?.toDouble()??0))),ListTile(title:const Text('Долг'),trailing:Text(money((e.value['debt'] as num?)?.toDouble()??0)))]));}))]),
   'clients':Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(workspaceTitle('reports','clients','По заказчикам'),style:Theme.of(context).textTheme.titleLarge),if(byClient.isEmpty)const ListTile(title:Text('Нет заказчиков для отображения')),...byClient.entries.map((e){final total=e.value.fold<double>(0,(s,r)=>s+accrued(r));final received=e.value.fold<double>(0,(s,r)=>s+val(r['advances_paid']));final debtSum=e.value.fold<double>(0,(s,r)=>s+debt(r));return Card(child:ExpansionTile(title:Text(reportClientName(e.key)),subtitle:Text('${e.value.length} заказов · ${money(total)} начислено'),children:[if(reportClient(e.key)!=null)...(){final cl=reportClient(e.key)!;final phone=(cl['phone']??'').toString().trim();final address=(cl['address']??'').toString().trim();return [if(phone.isNotEmpty)ListTile(leading:const Icon(Icons.phone_outlined),title:const Text('Телефон'),subtitle:Text(phone)),if(address.isNotEmpty)ListTile(leading:const Icon(Icons.location_on_outlined),title:const Text('Адрес клиента'),subtitle:Text(address))];}(),ListTile(title:const Text('Получено'),trailing:Text(money(received))),ListTile(title:const Text('Долг'),trailing:Text(money(debtSum))),...e.value.map((r)=>ListTile(title:Text('Заказ №${r['number']}'),subtitle:Text('${r['accepted']??''} · ${r['status']=='done'?'Выполнен':'В работе'}'),trailing:Text(money(accrued(r))),onTap:()=>openOrderDetails(r)))]));})])
  };
  final visible=sections.keys.where((id)=>reportWidgets[id]??true).toList()..sort((a,b){final ai=(reportConfig[a]?['sort_order'] as num?)?.toInt()??999;final bi=(reportConfig[b]?['sort_order'] as num?)?.toInt()??999;return ai.compareTo(bi);});
  return ListView(padding:const EdgeInsets.all(14),children:[mascotHeader('Аналитика'),const SizedBox(height:8),LayoutBuilder(builder:(context,constraints){final gap=12.0;final children=<Widget>[];for(final id in visible){final span=(reportConfig[id]?['span'] as num?)?.toInt()??2;final width=span==1&&constraints.maxWidth>=620?(constraints.maxWidth-gap)/2:constraints.maxWidth;children.add(SizedBox(width:width,child:sections[id]!));}return Wrap(spacing:gap,runSpacing:gap,children:children);})]);
 }
 Widget financePage(){
  final debtors=orders.where((r)=>debt(r)>0).toList();
  final incoming=transactions.where((r)=>r['type']=='payment').fold<double>(0,(s,r)=>s+val(r['amount']));
  final outgoing=transactions.where((r)=>r['type']=='expense').fold<double>(0,(s,r)=>s+val(r['amount']));
  final totalAccrued=orders.fold<double>(0,(s,r)=>s+accrued(r));
  final totalPaid=orders.fold<double>(0,(s,r)=>s+val(r['advances_paid']));
  final showBalance=financeWidgets['balance']??true;
  final showAccruals=financeWidgets['accruals']??true;
  final showReceivables=financeWidgets['receivables']??true;
  final showTransactions=financeWidgets['transactions']??true;
  final tabKeys=<String>[];
  if(showBalance||showAccruals)tabKeys.add('balance');
  if(showReceivables)tabKeys.add('receivables');
  if(showTransactions)tabKeys.add('transactions');
  tabKeys.sort((a,b){
   int order(String key){
    if(key=='balance'){
     final values=<int>[];
     if(showBalance)values.add((financeConfig['balance']?['sort_order'] as num?)?.toInt()??999);
     if(showAccruals)values.add((financeConfig['accruals']?['sort_order'] as num?)?.toInt()??999);
     return values.reduce((x,y)=>x<y?x:y);
    }
    return (financeConfig[key]?['sort_order'] as num?)?.toInt()??999;
   }
   return order(a).compareTo(order(b));
  });
  final tabs=<Tab>[];
  final pages=<Widget>[];
  for(final key in tabKeys){
   if(key=='balance'){
    final title=showBalance?workspaceTitle('finance','balance','Баланс'):workspaceTitle('finance','accruals','Начисления');
    tabs.add(Tab(text:title));
    final financeBlocks=<Widget>[];
    if(showBalance)financeBlocks.add(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Text(workspaceTitle('finance','balance','Общий баланс'),style:Theme.of(context).textTheme.titleMedium),
     Card(child:Padding(padding:const EdgeInsets.all(20),child:Text(money(incoming-outgoing),style:Theme.of(context).textTheme.headlineLarge?.copyWith(fontWeight:FontWeight.bold)))),
     cardMetric('Поступления',incoming,Icons.south_west,color:Colors.green),
     cardMetric('Выплаты',outgoing,Icons.north_east,color:Colors.orange),
    ]));
    if(showAccruals)financeBlocks.add(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Text(workspaceTitle('finance','accruals','Начисления по заказам'),style:Theme.of(context).textTheme.titleMedium),
     cardMetric('Начислено по заказам',totalAccrued,Icons.calculate_outlined,color:Colors.blue),
     cardMetric('Получено по заказам',totalPaid,Icons.payments_outlined,color:Colors.teal),
     cardMetric('Остаток к выплате',orders.fold<double>(0,(s,r)=>s+debt(r)),Icons.hourglass_bottom,color:Colors.orange),
    ]));
    pages.add(ListView(padding:const EdgeInsets.all(14),children:[
     mascotHeader('Финансы'),
     LayoutBuilder(builder:(context,constraints){
      const gap=12.0;
      return Wrap(spacing:gap,runSpacing:gap,children:[
       for(var i=0;i<financeBlocks.length;i++)
        SizedBox(width:(constraints.maxWidth>=620&&(financeConfig[i==0&&showBalance?'balance':'accruals']?['span'] as num?)?.toInt()==1)?(constraints.maxWidth-gap)/2:constraints.maxWidth,child:financeBlocks[i]),
      ]);
     }),
    ]));
   }else if(key=='receivables'){
    tabs.add(Tab(text:workspaceTitle('finance','receivables','Долги')));
    pages.add(debtors.isEmpty?const Center(child:Padding(padding:EdgeInsets.all(30),child:Text('Задолженностей нет'))):LayoutBuilder(builder:(context,constraints){
     const gap=12.0;final span=(financeConfig['receivables']?['span'] as num?)?.toInt()??2;
     final width=span==1&&constraints.maxWidth>=620?(constraints.maxWidth-gap)/2:constraints.maxWidth;
     return SingleChildScrollView(padding:const EdgeInsets.all(12),child:Wrap(spacing:gap,runSpacing:gap,children:debtors.map((r)=>SizedBox(width:width,child:Card(child:ListTile(title:Text('${r['customer']} · №${r['number']}',maxLines:2,overflow:TextOverflow.ellipsis),subtitle:Text('Долг: ${money(debt(r))}',maxLines:1,overflow:TextOverflow.ellipsis),trailing:const Icon(Icons.chevron_right),onTap:()=>editOrder(r))))).toList()));
    }));
   
   }else if(key=='transactions'){
    tabs.add(Tab(text:workspaceTitle('finance','transactions','История')));
    pages.add(transactions.isEmpty?const Center(child:Padding(padding:EdgeInsets.all(30),child:Text('Операций пока нет'))):LayoutBuilder(builder:(context,constraints){
     const gap=12.0;final span=(financeConfig['transactions']?['span'] as num?)?.toInt()??2;
     final width=span==1&&constraints.maxWidth>=620?(constraints.maxWidth-gap)/2:constraints.maxWidth;
     return SingleChildScrollView(padding:const EdgeInsets.all(12),child:Wrap(spacing:gap,runSpacing:gap,children:transactions.map((r){
      final inc=r['type']=='payment';
      final related=orders.where((o)=>o['id']==r['order_id']).toList();
      return SizedBox(width:width,child:Card(child:ListTile(
       leading:Icon(inc?Icons.add_circle:Icons.remove_circle,color:inc?Colors.green:Colors.orange),
       title:Text('${inc?'Оплата':'Выплата'}${related.isEmpty?'':' · №${related.first['number']}'}',maxLines:2,overflow:TextOverflow.ellipsis),
       subtitle:Text('${r['date']} · ${r['note']??''}',maxLines:2,overflow:TextOverflow.ellipsis),
       trailing:Row(mainAxisSize:MainAxisSize.min,children:[
        ConstrainedBox(constraints:const BoxConstraints(maxWidth:90),child:Text('${inc?'+':'−'}${money(val(r['amount']))}',maxLines:1,overflow:TextOverflow.ellipsis,textAlign:TextAlign.end,style:TextStyle(color:inc?Colors.green:Colors.orange,fontSize:12))),
        PopupMenuButton<String>(tooltip:'Действия',onSelected:(v){if(v=='edit')editOperation(r);if(v=='delete')deleteOperation(r);},itemBuilder:(c)=>const[PopupMenuItem(value:'edit',child:Text('Изменить')),PopupMenuItem(value:'delete',child:Text('Удалить'))]),
       ]),
      )));
     }).toList()));
    }));
   }
   }
  }
  final empty=pages.isEmpty;
  return DefaultTabController(length:empty?1:pages.length,child:Column(children:[
   if(!empty)TabBar(isScrollable:true,tabAlignment:TabAlignment.start,tabs:tabs),
   Expanded(child:empty?const Center(child:Padding(padding:EdgeInsets.all(24),child:Text('Все блоки скрыты в конструкторе финансов.'))):TabBarView(children:pages)),
  ]));
 }
 Future<void> openClientDetails(Map<String,Object?> client)async{
  final id=client['id'];
  final linked=orders.where((o)=>o['client_id']==id).toList();
  final orderIds=linked.map((o)=>o['id']).whereType<int>().toSet();
  final history=transactions.where((t)=>orderIds.contains(t['order_id'])).toList()
   ..sort((a,b)=>(b['id'] as int).compareTo(a['id'] as int));
  final totalAccrued=linked.fold<double>(0,(sum,o)=>sum+accrued(o));
  final totalPaid=linked.fold<double>(0,(sum,o)=>sum+val(o['advances_paid']));
  final totalDebt=linked.fold<double>(0,(sum,o)=>sum+debt(o));
  final totalPayments=history.where((t)=>t['type']=='payment').fold<double>(0,(sum,t)=>sum+val(t['amount']));
  final totalFiles=allFiles.where((f)=>orderIds.contains(f['order_id'])).length;
  final clientMessages=allMessages.where((m)=>orderIds.contains(m['order_id'])).toList()
   ..sort((a,b)=>DateTime.parse((b['created_at']??'1970-01-01').toString()).compareTo(DateTime.parse((a['created_at']??'1970-01-01').toString())));
  final recentMessages=clientMessages.take(8).toList();
  final totalMessages=clientMessages.length;
  await showDialog<void>(context:context,builder:(dialogContext)=>AlertDialog(
   title:Text((client['name']??'Клиент').toString()),
   content:ConstrainedBox(constraints:const BoxConstraints(maxWidth:460,maxHeight:560),child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
    if((client['phone']??'').toString().isNotEmpty)ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.phone_outlined),title:Text(client['phone'].toString())),
    if((client['address']??'').toString().isNotEmpty)ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.location_on_outlined),title:Text(client['address'].toString())),
    if((client['note']??'').toString().isNotEmpty)ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.notes_outlined),title:Text(client['note'].toString())),
    const Divider(),
    const Padding(padding:EdgeInsets.symmetric(vertical:6),child:Text('Финансы по клиенту',style:TextStyle(fontWeight:FontWeight.bold))),
    Wrap(spacing:8,runSpacing:8,children:[
     _clientMetric('Начислено',money(totalAccrued),Icons.request_quote_outlined),
     _clientMetric('Получено',money(totalPaid),Icons.payments_outlined),
     _clientMetric('Остаток',money(totalDebt),Icons.account_balance_wallet_outlined),
    ]),
    Padding(padding:const EdgeInsets.only(top:6),child:Text('По истории операций: ${money(totalPayments)} поступлений',style:Theme.of(context).textTheme.bodySmall)),
    const Divider(),
    Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Row(children:[Expanded(child:Text('Заказы · ${linked.length}',style:const TextStyle(fontWeight:FontWeight.bold))),TextButton.icon(onPressed:()async{Navigator.pop(dialogContext);final created=await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>OrderForm(client:client)));if(created==true)await refresh();},icon:const Icon(Icons.add,size:18),label:const Text('Новый заказ'))])),
    if(linked.isEmpty)const Text('У клиента пока нет связанных заказов.'),
    ...linked.map((o){
     final oid=o['id'];
     final files=allFiles.where((f)=>f['order_id']==oid).length;
     final messages=allMessages.where((m)=>m['order_id']==oid).length;
     return ListTile(contentPadding:EdgeInsets.zero,title:Text('№${o['number']??'—'} · ${o['customer']??''}',maxLines:1,overflow:TextOverflow.ellipsis),subtitle:Text('${(o['status']??'').toString()} · Долг: ${money(debt(o))} · Файлы: $files · Сообщения: $messages',maxLines:2,overflow:TextOverflow.ellipsis),trailing:IconButton(tooltip:'Повторить заказ',visualDensity:VisualDensity.compact,icon:const Icon(Icons.copy_outlined),onPressed:()async{Navigator.pop(dialogContext);final created=await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>OrderForm(copyFrom:o)));if(created==true)await refresh();}),onTap:(){Navigator.pop(dialogContext);openOrderDetails(o);});
    }),
    const Divider(),
    Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Text('История общения · $totalMessages',style:const TextStyle(fontWeight:FontWeight.bold))),
    if(recentMessages.isEmpty)const Text('Комментариев по заказам пока нет.'),
    ...recentMessages.map((m){
     final order=linked.where((o)=>o['id']==m['order_id']).firstOrNull;
     final created=DateTime.tryParse((m['created_at']??'').toString());
     return ListTile(contentPadding:EdgeInsets.zero,dense:true,leading:const Icon(Icons.chat_bubble_outline),title:Text((m['text']??'').toString(),maxLines:3,overflow:TextOverflow.ellipsis),subtitle:Text('Заказ №${order?['number']??'—'}${created==null?'':' · ${DateFormat('dd.MM.yyyy HH:mm').format(created)}'}',maxLines:1,overflow:TextOverflow.ellipsis),onTap:order==null?null:(){Navigator.pop(dialogContext);openOrderDetails(order);});
    }),
    if(clientMessages.length>recentMessages.length)Padding(padding:const EdgeInsets.only(bottom:6),child:Text('Показаны последние ${recentMessages.length} из $totalMessages комментариев.',style:Theme.of(context).textTheme.bodySmall)),
    const Divider(),
    Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Text('История операций · ${history.length}',style:const TextStyle(fontWeight:FontWeight.bold))),
    if(history.isEmpty)const Text('Связанных финансовых операций пока нет.'),
    ...history.map((t){
     final incoming=t['type']=='payment';
     return ListTile(contentPadding:EdgeInsets.zero,dense:true,leading:Icon(incoming?Icons.south_west:Icons.north_east,color:incoming?Colors.green:Colors.orange),title:Text('${incoming?'Поступление':'Выплата'} · ${money(val(t['amount']))}',maxLines:1,overflow:TextOverflow.ellipsis),subtitle:Text('${t['date']??''}${(t['note']??'').toString().isEmpty?'':' · ${t['note']}'}',maxLines:2,overflow:TextOverflow.ellipsis));
    }),
    const Divider(),
    Text('Материалы заказов: $totalFiles файлов · $totalMessages сообщений',style:Theme.of(context).textTheme.bodySmall),
   ]))),
   actions:[TextButton(onPressed:()=>Navigator.pop(dialogContext),child:const Text('Закрыть')),FilledButton.icon(onPressed:(){Navigator.pop(dialogContext);editClient(client);},icon:const Icon(Icons.edit_outlined),label:const Text('Изменить'))],
  ));
 }
 Widget _clientMetric(String title,String value,IconData icon)=>SizedBox(width:126,child:Card(margin:EdgeInsets.zero,child:Padding(padding:const EdgeInsets.all(9),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(icon,size:18,color:Theme.of(context).colorScheme.primary),const SizedBox(height:5),Text(title,style:Theme.of(context).textTheme.bodySmall),Text(value,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.bold))]))));

 Widget clientsPage(){
  String query='';
  return StatefulBuilder(builder:(context,setLocal)=>LayoutBuilder(builder:(context,constraints){
   final compact=constraints.maxWidth<390;
   final q=query.trim().toLowerCase();
   final visible=clients.where((e)=>['name','phone','address','note'].any((k)=>(e[k]??'').toString().toLowerCase().contains(q))).toList();
   return ListView(padding:EdgeInsets.all(compact?10:14),children:[
    Stack(children:[mascotHeader('Клиенты'),Positioned(right:4,top:28,child:IconButton(onPressed:()=>editClient(),icon:const Icon(Icons.person_add_alt_1,color:Color(0xffe52ca8))))]),
    const SizedBox(height:10),
    TextField(onChanged:(v)=>setLocal(()=>query=v),decoration:InputDecoration(prefixIcon:const Icon(Icons.search),hintText:'Поиск по имени, телефону или адресу',border:const OutlineInputBorder())),
    const SizedBox(height:8),
    if(clients.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(horizontal:4,vertical:4),child:Text(q.isEmpty?'Всего клиентов: ${clients.length}':'Найдено: ${visible.length}',style:Theme.of(context).textTheme.bodySmall)),
    if(clients.isEmpty)const Card(child:ListTile(leading:Icon(Icons.people_outline),title:Text('Клиентов пока нет'),subtitle:Text('Добавьте клиента, чтобы выбирать его при создании заказа.'))),
    if(clients.isNotEmpty&&visible.isEmpty)const Card(child:ListTile(leading:Icon(Icons.search_off),title:Text('Ничего не найдено'),subtitle:Text('Попробуйте изменить поисковый запрос.'))),
    ...visible.map((e){
     final id=e['id'];
     final count=orders.where((r)=>r['client_id']==id).length;
     final phone=(e['phone']??'').toString(),address=(e['address']??'').toString();
     return Card(child:InkWell(borderRadius:BorderRadius.circular(12),onTap:()=>openClientDetails(e),child:Padding(padding:EdgeInsets.symmetric(horizontal:compact?10:14,vertical:compact?10:12),child:Row(children:[
      CircleAvatar(radius:compact?18:21,child:const Icon(Icons.person_outline)),const SizedBox(width:10),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
       Text((e['name']??'Без имени').toString(),maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w600)),
       if(phone.isNotEmpty)Padding(padding:const EdgeInsets.only(top:3),child:Text(phone,maxLines:1,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.bodySmall)),
       if(address.isNotEmpty)Padding(padding:const EdgeInsets.only(top:2),child:Text(address,maxLines:compact?1:2,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.bodySmall)),
       Padding(padding:const EdgeInsets.only(top:4),child:Text('$count заказ(ов)',style:TextStyle(fontSize:11,color:Theme.of(context).colorScheme.primary,fontWeight:FontWeight.w600))),
      ])),
      PopupMenuButton<String>(tooltip:'Действия с клиентом',onSelected:(v){if(v=='edit')editClient(e);if(v=='delete')deleteClient(e);},itemBuilder:(c)=>const[PopupMenuItem(value:'edit',child:Text('Изменить')),PopupMenuItem(value:'delete',child:Text('Удалить'))])
     ]))));
    })
   ]);
  }));
}
  Widget profilePage(){
  final prefsFuture=SharedPreferences.getInstance();
  const accentChoices=[0xffd936a8,0xff892c80,0xff7d2475,0xff651f62];
  return ListView(padding:const EdgeInsets.fromLTRB(14,12,14,24),children:[
   mascotHeader('Профиль',sleeping:true),
   const SizedBox(height:8),
   Card(child:ListTile(leading:CircleAvatar(backgroundColor:Color(widget.accent).withOpacity(.14),child:Icon(Icons.pets,color:Color(widget.accent))),title:const Text('MZ · NULLb!rd'),subtitle:const Text('Рабочее пространство и настройки'))),
   const SizedBox(height:8),
   Text('Визуальная тема',style:Theme.of(context).textTheme.titleLarge),
   const SizedBox(height:4),
   Text('Меняет всё оформление приложения: фон, карточки, поверхности, текст, кнопки и навигацию.',style:Theme.of(context).textTheme.bodySmall),
   const SizedBox(height:10),
   ...mzThemes.map((t){
    final selected=t.id==widget.themeId;
    return Card(child:InkWell(borderRadius:BorderRadius.circular(18),onTap:()=>widget.onSettings(t.id,t.accent,widget.scale),child:Padding(padding:const EdgeInsets.all(12),child:Row(children:[
     Container(width:52,height:42,decoration:BoxDecoration(color:Color(t.background),borderRadius:BorderRadius.circular(12),border:Border.all(color:Color(t.border))),child:Center(child:Container(width:29,height:22,decoration:BoxDecoration(color:Color(t.surface),borderRadius:BorderRadius.circular(7)),child:Align(alignment:Alignment.centerRight,child:Container(width:9,height:22,decoration:BoxDecoration(color:Color(t.accent),borderRadius:BorderRadius.circular(5))))))),
     const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(t.name,style:const TextStyle(fontWeight:FontWeight.w700)),Text(t.description,style:Theme.of(context).textTheme.bodySmall)])),
     if(selected)Icon(Icons.check_circle,color:Color(widget.accent)) else Icon(Icons.circle_outlined,color:Theme.of(context).colorScheme.outline),
    ]))));
   }),
   const SizedBox(height:12),
   Card(child:Column(children:[
    ListTile(title:const Text('Акцентный цвет'),subtitle:const Text('Фирменные оттенки MZ')),
    Padding(padding:const EdgeInsets.fromLTRB(16,0,16,16),child:Wrap(spacing:14,runSpacing:10,children:accentChoices.map((c)=>InkWell(onTap:()=>widget.onSettings(widget.themeId,c,widget.scale),child:CircleAvatar(backgroundColor:Color(c),radius:17,child:widget.accent==c?const Icon(Icons.check,color:Colors.white,size:17):null))).toList())),
   ])),
   Card(child:Column(children:[
    ListTile(title:Text('Масштаб интерфейса · ${(widget.scale.clamp(.6,1.0)*100).round()}%'),subtitle:const Text('Меняет размеры текста, кнопок и нижней навигации')),
    Slider(min:.6,max:1.0,divisions:8,value:widget.scale.clamp(.6,1.0).toDouble(),onChanged:(v)=>widget.onSettings(widget.themeId,widget.accent,v)),
   ])),
   Card(child:SwitchListTile(title:const Text('Округлять суммы до рублей'),subtitle:Text(roundMoney?'Копейки скрыты':'Показывать копейки'),value:roundMoney,onChanged:(v)async{roundMoney=v;final p=await prefsFuture;await p.setBool('roundMoney',v);if(mounted)setState((){});})),
  ]);
 }
 Widget _navItem(int index,IconData icon,String label){
  final selected=tab==index;
  final accent=Color(widget.accent);
  final navScale=widget.scale.clamp(.6,1.0).toDouble();
  return Expanded(child:InkWell(
   borderRadius:BorderRadius.circular(18),
   onTap:()=>setState(()=>tab=index),
   child:AnimatedContainer(
    duration:const Duration(milliseconds:200),
    curve:Curves.easeOutCubic,
    margin:EdgeInsets.symmetric(horizontal:2*navScale,vertical:2*navScale),
    padding:EdgeInsets.symmetric(vertical:4*navScale,horizontal:1*navScale),
    decoration:BoxDecoration(
     color:selected?accent.withOpacity(.14):Colors.transparent,
     borderRadius:BorderRadius.circular(16),
    ),
    child:Column(mainAxisAlignment:MainAxisAlignment.center,mainAxisSize:MainAxisSize.min,children:[
     Icon(icon,color:selected?accent:Theme.of(context).colorScheme.onSurface.withOpacity(.72),size:16*navScale),
     SizedBox(height:3*navScale),
     Text(label,maxLines:1,softWrap:false,overflow:TextOverflow.ellipsis,textAlign:TextAlign.center,
      style:TextStyle(fontSize:8*navScale,fontWeight:selected?FontWeight.w700:FontWeight.w500,color:selected?accent:Theme.of(context).colorScheme.onSurface.withOpacity(.78))),
    ]),
   ),
  ));
 }
 @override Widget build(BuildContext context){
  final pages=[ordersPage(),reportsPage(),financePage(),clientsPage(),profilePage()];
  final accent=Color(widget.accent);
  final scheme=Theme.of(context).colorScheme;
  final navScale=widget.scale.clamp(.6,1.0).toDouble();
  return Scaffold(
   appBar:AppBar(title:Text(tab==0?'MZ':const ['Заказы','Отчёты','Финансы','Клиенты','Профиль'][tab]),actions:[if(tab==1||tab==2)IconButton(tooltip:'Настроить рабочую панель',onPressed:()=>openWorkspaceBuilder(tab==1?'reports':'finance'),icon:const Icon(Icons.dashboard_customize_outlined)),IconButton(tooltip:'Поиск по приложению',onPressed:globalSearch,icon:const Icon(Icons.search)),if(tab==2)IconButton(tooltip:'Добавить финансовую операцию',onPressed:addOperation,icon:const Icon(Icons.add_circle_outline))]),
   body:pages[tab],
   bottomNavigationBar:SafeArea(top:false,child:Padding(
    padding:EdgeInsets.fromLTRB(12*navScale,5*navScale,12*navScale,3*navScale),
    child:SizedBox(height:78*navScale,child:Transform.translate(offset:Offset(0,-18*navScale),child:Stack(clipBehavior:Clip.none,alignment:Alignment.bottomCenter,children:[
     Container(
      height:58*navScale,
      padding:EdgeInsets.fromLTRB(5*navScale,5*navScale,5*navScale,4*navScale),
      decoration:BoxDecoration(
       color:Theme.of(context).cardColor,
       borderRadius:BorderRadius.circular(25*navScale),
       border:Border.all(color:scheme.outlineVariant.withOpacity(.42)),
       boxShadow:[BoxShadow(color:Colors.black.withOpacity(.16),blurRadius:16,offset:const Offset(0,5))],
      ),
      child:Row(children:[
       _navItem(0,Icons.receipt_long_outlined,'Заказы'),
       _navItem(1,Icons.assessment_outlined,'Отчёты'),
       _navItem(2,Icons.account_balance_wallet_outlined,'Финансы'),
       _navItem(3,Icons.people_alt_outlined,'Клиенты'),
       _navItem(4,Icons.person_outline,'Профиль'),
      ]),
     ),
     Positioned(right:5*navScale,top:0,child:Material(
      color:accent,shape:const CircleBorder(),elevation:5,
      child:InkWell(customBorder:const CircleBorder(),onTap:()=>editOrder(),
       child:SizedBox(width:38*navScale,height:38*navScale,child:Icon(Icons.add,color:scheme.onPrimary,size:21*navScale))),
     )),
    ]))),
   )),
  );
 }
}


class MZWorkspaceBuilder extends StatefulWidget {
 final String kind;
 const MZWorkspaceBuilder({super.key,required this.kind});
 @override State<MZWorkspaceBuilder> createState()=>_MZWorkspaceBuilderState();
}
class _MZWorkspaceBuilderState extends State<MZWorkspaceBuilder> {
 late List<Map<String,Object?>> items;
 int? selected;
 bool loading=true;
 bool mobileShowDetails=false;
 String get storageKey=>'mz_builder_${widget.kind}_v1';
 final Map<String,List<Map<String,Object?>>> catalogs={
  'reports':[
   {'id':'kpi_orders','title':'Ключевые показатели','description':'Всего заказов, за месяц, в работе и выполнено','type':'Показатели','enabled':true,'span':2},
   {'id':'funnel','title':'Воронка заказов','description':'Переходы между этапами и конверсия','type':'Аналитика','enabled':true,'span':2},
   {'id':'money','title':'Финансовые показатели','description':'Начислено, получено, задолженность и денежный поток','type':'Финансы','enabled':true,'span':2},
   {'id':'monthly','title':'Динамика по месяцам','description':'Сравнение заказов и сумм по периодам','type':'Графики','enabled':true,'span':2},
   {'id':'clients','title':'Аналитика по клиентам','description':'Заказы, начисления и долг по каждому клиенту','type':'Срезы','enabled':true,'span':2},
  ],
  'finance':[
   {'id':'balance','title':'Денежный баланс','description':'Поступления, выплаты и чистый поток','type':'Показатели','enabled':true,'span':2},
   {'id':'receivables','title':'Дебиторская задолженность','description':'Список клиентов и заказов с долгом','type':'Контроль','enabled':true,'span':2},
   {'id':'transactions','title':'Журнал операций','description':'Все поступления и выплаты с детализацией','type':'Операции','enabled':true,'span':2},
   {'id':'accruals','title':'Начисления по заказам','description':'Начислено, авансы и остаток к выплате','type':'Показатели','enabled':true,'span':2},
  ],
 };
 @override void initState(){super.initState();load();}
 Future<void> load()async{
  final defaults=(catalogs[widget.kind]??catalogs['reports']!).map((e)=>Map<String,Object?>.from(e)).toList();
  final prefs=await SharedPreferences.getInstance();final raw=prefs.getString(storageKey);
  if(raw!=null){try{final saved=(jsonDecode(raw) as List).cast<Map>();final byId={for(final e in defaults)e['id']:e};final restored=<Map<String,Object?>>[];for(final entry in saved){final id=entry['id'];if(byId.containsKey(id)){final merged=Map<String,Object?>.from(byId[id as String]!);merged.addAll(Map<String,Object?>.from(entry));restored.add(merged);byId.remove(id);}}if(mounted)setState((){items=restored;selected=restored.isEmpty?null:0;loading=false;});return;}catch(_){}}
  if(mounted)setState((){items=defaults;selected=defaults.isEmpty?null:0;loading=false;});
 }
 Future<void> save()async{final prefs=await SharedPreferences.getInstance();await prefs.setString(storageKey,jsonEncode(items));if(mounted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Конфигурация сохранена')));Navigator.pop(context,true);}}
 Future<void> editItem(int index)async{
  final item=items[index];final title=TextEditingController(text:'${item['title']}');String span='${item['span']??2}';
  final ok=await showDialog<bool>(context:context,builder:(c)=>StatefulBuilder(builder:(c,setD)=>AlertDialog(title:const Text('Свойства элемента'),content:Column(mainAxisSize:MainAxisSize.min,children:[
   TextField(controller:title,decoration:const InputDecoration(labelText:'Название элемента')),
   const SizedBox(height:12),
   DropdownButtonFormField<String>(value:span,decoration:const InputDecoration(labelText:'Ширина блока'),items:const[DropdownMenuItem(value:'1',child:Text('Половина строки')),DropdownMenuItem(value:'2',child:Text('Вся строка'))],onChanged:(v)=>setD(()=>span=v??'2')),
   const SizedBox(height:8),Align(alignment:Alignment.centerLeft,child:Text('Тип: ${item['type']} · Источник: данные MZ',style:Theme.of(context).textTheme.bodySmall)),
  ]),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Применить'))])));
  if(ok==true&&title.text.trim().isNotEmpty)setState((){items[index]['title']=title.text.trim();items[index]['span']=int.parse(span);});
  title.dispose();
 }
 Widget _structurePane()=>Column(children:[
  Padding(padding:const EdgeInsets.fromLTRB(12,14,12,8),child:Row(children:[Expanded(child:Text('СТРУКТУРА ЭКРАНА',style:Theme.of(context).textTheme.labelLarge?.copyWith(letterSpacing:1,fontWeight:FontWeight.bold))),Text('${items.where((e)=>e['enabled']==true).length} / ${items.length}',style:Theme.of(context).textTheme.labelMedium)])),
  Expanded(child:ReorderableListView.builder(
   padding:const EdgeInsets.fromLTRB(8,0,8,12),itemCount:items.length,
   onReorder:(a,b){setState((){if(b>a)b--;final moved=items.removeAt(a);items.insert(b,moved);if(selected!=null){if(selected==a){selected=b;}else if(a<selected!&&b>=selected!){selected=selected!-1;}else if(a>selected!&&b<=selected!){selected=selected!+1;}}});},
   itemBuilder:(context,index){
    final e=items[index];final chosen=selected==index;
    return Card(key:ValueKey(e['id']),margin:const EdgeInsets.symmetric(vertical:4),child:ListTile(
     selected:chosen,onTap:()=>setState((){selected=index;mobileShowDetails=true;}),
     leading:const Icon(Icons.drag_indicator),
     title:Text('${e['title']}',maxLines:1,overflow:TextOverflow.ellipsis),
     subtitle:Text('${e['type']} · ${e['span']==1?'½ ширины':'полная ширина'}'),
     trailing:PopupMenuButton<String>(tooltip:'Действия с элементом',onSelected:(v)async{
      if(v=='edit')await editItem(index);
      if(v=='delete'){final ok=await showDialog<bool>(context:context,builder:(d)=>AlertDialog(title:const Text('Удалить элемент?'),content:Text('«${e['title']}» будет удалён из конфигурации.'),actions:[TextButton(onPressed:()=>Navigator.pop(d,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(d,true),child:const Text('Удалить'))]));if(ok==true&&mounted)setState((){items.removeAt(index);if(items.isEmpty){selected=null;mobileShowDetails=false;}else{selected=(selected??0).clamp(0,items.length-1).toInt();}});}
     },itemBuilder:(c)=>const[PopupMenuItem(value:'edit',child:ListTile(leading:Icon(Icons.tune),title:Text('Настроить'))),PopupMenuItem(value:'delete',child:ListTile(leading:Icon(Icons.delete_outline),title:Text('Удалить')))]),
    ));
   },
  )),
 ]);
 Widget _detailsPane(bool mobile){
  final active=selected==null?null:items[selected!];
  if(active==null)return Center(child:TextButton.icon(onPressed:()=>setState(()=>mobileShowDetails=false),icon:const Icon(Icons.arrow_back),label:const Text('К структуре')));
  return Column(children:[
   if(mobile)Padding(padding:const EdgeInsets.fromLTRB(8,4,12,0),child:Row(children:[IconButton(onPressed:()=>setState(()=>mobileShowDetails=false),icon:const Icon(Icons.arrow_back),tooltip:'К структуре'),Expanded(child:Text('Настройка элемента',style:Theme.of(context).textTheme.titleMedium)),IconButton(onPressed:()=>editItem(selected!),icon:const Icon(Icons.tune),tooltip:'Изменить свойства')])),
   Expanded(child:ListView(padding:const EdgeInsets.all(16),children:[
    if(!mobile)Row(children:[Expanded(child:Text('СВОЙСТВА ЭЛЕМЕНТА',style:Theme.of(context).textTheme.labelLarge?.copyWith(letterSpacing:1,fontWeight:FontWeight.bold))),IconButton(onPressed:()=>editItem(selected!),icon:const Icon(Icons.tune),tooltip:'Настроить')]),
    Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Row(children:[Icon(Icons.dashboard_customize_outlined,color:Theme.of(context).colorScheme.primary),const SizedBox(width:8),Text('${active['type']}',style:Theme.of(context).textTheme.labelLarge)]),
     const SizedBox(height:10),Text('${active['title']}',style:Theme.of(context).textTheme.titleLarge),const SizedBox(height:6),Text('${active['description']}'),
     const Divider(height:24),_propertyLine('Идентификатор','${active['id']}'),_propertyLine('Источник данных','База MZ'),_propertyLine('Размещение',active['span']==1?'Половина строки':'Полная ширина'),
     SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Показывать на экране'),value:active['enabled']==true,onChanged:(v)=>setState(()=>active['enabled']=v)),
    ]))),
    const SizedBox(height:12),Text('ПРЕДПРОСМОТР',style:Theme.of(context).textTheme.labelLarge?.copyWith(letterSpacing:1,fontWeight:FontWeight.bold)),
    Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Text('${active['title']}',style:Theme.of(context).textTheme.titleMedium),const SizedBox(height:12),Container(height:active['id']=='funnel'?104:64,width:double.infinity,decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(12)),child:Center(child:Icon(active['id']=='funnel'?Icons.filter_alt:active['id']=='monthly'?Icons.show_chart:Icons.analytics_outlined,size:30,color:Theme.of(context).colorScheme.primary))),const SizedBox(height:8),Text('${active['description']}',style:Theme.of(context).textTheme.bodySmall),
    ]))),
    const SizedBox(height:8),OutlinedButton.icon(onPressed:()=>editItem(selected!),icon:const Icon(Icons.tune),label:const Text('Настроить элемент')),
   ])),
  ]);
 }
 @override Widget build(BuildContext context){
  if(loading)return const Scaffold(body:Center(child:CircularProgressIndicator()));
  final title=widget.kind=='reports'?'Конструктор статистики':'Конструктор финансов';
  return Scaffold(appBar:AppBar(title:Text(title),actions:[TextButton.icon(onPressed:save,icon:const Icon(Icons.save_outlined),label:const Text('Сохранить'))]),
   body:LayoutBuilder(builder:(context,constraints){
    final wide=constraints.maxWidth>700;
    if(wide)return Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[SizedBox(width:constraints.maxWidth*.36,child:_structurePane()),const VerticalDivider(width:1),Expanded(child:_detailsPane(false))]);
    return mobileShowDetails
      ?_detailsPane(true)
      :_structurePane();
   }),

  );
 }
 Widget _propertyLine(String a,String b)=>Padding(padding:const EdgeInsets.symmetric(vertical:4),child:Row(children:[Expanded(child:Text(a,style:Theme.of(context).textTheme.bodySmall)),Text(b,style:Theme.of(context).textTheme.bodyMedium)]));
}

class OrderTemplateSettings extends StatefulWidget {
 const OrderTemplateSettings({super.key});
 @override
 State<OrderTemplateSettings> createState()=>_OrderTemplateSettingsState();
}
class _OrderTemplateSettingsState extends State<OrderTemplateSettings> {
 List<Map<String,Object?>> fields=[],blocks=[];
 List<Map<String,Object?>> standardFields=[
  {'key':'number','label':'Номер заказа','visible':true,'required':false,'section':'Основное'},
  {'key':'customer','label':'Заказчик','visible':true,'required':true,'section':'Основное'},
  {'key':'address','label':'Адрес объекта','visible':true,'required':false,'section':'Основное'},
  {'key':'accepted','label':'Дата принятия','visible':true,'required':false,'section':'Основное'},
  {'key':'completed','label':'Дата выполнения','visible':true,'required':false,'section':'Основное'},
  {'key':'status','label':'Статус заказа','visible':true,'required':true,'section':'Основное'},
  {'key':'calculation','label':'Способ расчёта','visible':true,'required':false,'section':'Финансы'},
  {'key':'area','label':'Площадь, м²','visible':true,'required':false,'section':'Финансы'},
  {'key':'rate','label':'Цена за м², ₽','visible':true,'required':false,'section':'Финансы'},
  {'key':'fixed','label':'Фиксированная оплата, ₽','visible':true,'required':false,'section':'Финансы'},
  {'key':'contract','label':'Полная сумма договора, ₽','visible':true,'required':false,'section':'Финансы'},
  {'key':'percent','label':'Ваш процент, %','visible':true,'required':false,'section':'Финансы'},
  {'key':'measurement','label':'Доход за замер, ₽','visible':true,'required':false,'section':'Финансы'},
  {'key':'penalty','label':'Штраф, ₽','visible':true,'required':false,'section':'Финансы'},
  {'key':'paid','label':'Получено авансами и оплатами, ₽','visible':true,'required':false,'section':'Финансы'},
  {'key':'note','label':'Комментарий','visible':true,'required':false,'section':'Дополнительно'},
 ];
 @override void initState(){super.initState();load();}
 Future<void> load()async{
  final prefs=await SharedPreferences.getInstance();
  final saved=prefs.getString('mz_order_standard_fields_v1');
  if(saved!=null){try{final list=(jsonDecode(saved) as List).cast<Map>();for(final row in list){final i=standardFields.indexWhere((e)=>e['key']==row['key']);if(i>=0)standardFields[i].addAll(Map<String,Object?>.from(row));}}catch(_){}}
  final db=await openMZDatabase();
  final rows=await db.query('order_template_fields',orderBy:'sort_order,id');final b=await db.query('order_card_blocks',orderBy:'sort_order,id');
  if(mounted)setState((){fields=rows;blocks=b;});
 }
 Future<void> saveStandardFields()async{final p=await SharedPreferences.getInstance();await p.setString('mz_order_standard_fields_v1',jsonEncode(standardFields));}
 Future<void> editStandardField(Map<String,Object?> row)async{
  final label=TextEditingController(text:'${row['label']}');bool visible=row['visible']==true,required=row['required']==true;
  final ok=await showDialog<bool>(context:context,builder:(c)=>StatefulBuilder(builder:(c,setD)=>AlertDialog(title:Text('Поле: ${row['label']}'),content:Column(mainAxisSize:MainAxisSize.min,children:[
   TextField(controller:label,decoration:const InputDecoration(labelText:'Название поля')),
   SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Показывать в форме заказа'),value:visible,onChanged:(v)=>setD(()=>visible=v)),
   SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Обязательное заполнение'),value:required,onChanged:(v)=>setD(()=>required=v)),
   Align(alignment:Alignment.centerLeft,child:Text('Раздел: ${row['section']} · Системное поле',style:Theme.of(context).textTheme.bodySmall)),
  ]),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Сохранить'))])));
  if(ok==true&&label.text.trim().isNotEmpty){setState((){row['label']=label.text.trim();row['visible']=visible;row['required']=required;});await saveStandardFields();}
  label.dispose();
 }
 Future<void> moveBlock(int index,int direction)async{final next=index+direction;if(next<0||next>=blocks.length)return;final db=await openMZDatabase();final current=blocks[index],other=blocks[next];await db.update('order_card_blocks',{'sort_order':next},where:'id=?',whereArgs:[current['id']]);await db.update('order_card_blocks',{'sort_order':index},where:'id=?',whereArgs:[other['id']]);await load();}
 Future<void> toggleBlock(Map<String,Object?> row,bool visible)async{final db=await openMZDatabase();await db.update('order_card_blocks',{'visible':visible?1:0},where:'id=?',whereArgs:[row['id']]);await load();}
 Future<void> edit([Map<String,Object?>? row])async{
  final label=TextEditingController(text:'${row?['label']??''}');
  String type=(row?['type']??'text').toString();
  final ok=await showDialog<bool>(
   context:context,
   builder:(dialogContext)=>StatefulBuilder(
    builder:(dialogContext,setDialogState)=>AlertDialog(
     title:Text(row==null?'Новое поле':'Изменить поле'),
     content:SizedBox(
      width:double.maxFinite,
      child:Column(
       mainAxisSize:MainAxisSize.min,
       children:[
        TextField(controller:label,autofocus:true,decoration:const InputDecoration(labelText:'Название поля')),
        const SizedBox(height:12),
        DropdownButtonFormField<String>(
         initialValue:type,
         decoration:const InputDecoration(labelText:'Тип данных'),
         items:const[
          DropdownMenuItem(value:'text',child:Text('Текст')),
          DropdownMenuItem(value:'number',child:Text('Число')),
          DropdownMenuItem(value:'date',child:Text('Дата')),
         ],
         onChanged:(v)=>setDialogState(()=>type=v??'text'),
        ),
       ],
      ),
     ),
     actions:[
      TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('Отмена')),
      FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('Сохранить')),
     ],
    ),
   ),
  );
  if(ok==true&&label.text.trim().isNotEmpty){
   final db=await openMZDatabase();
   final data=<String,Object?>{'label':label.text.trim(),'type':type};
   if(row==null){
    data['visible']=1;data['sort_order']=fields.length;
    await db.insert('order_template_fields',data);
   }else{
    await db.update('order_template_fields',data,where:'id=?',whereArgs:[row['id']]);
   }
   await load();
  }
  label.dispose();
 }
 Future<void> toggle(Map<String,Object?> row,bool visible)async{
  final db=await openMZDatabase();
  await db.update('order_template_fields',{'visible':visible?1:0},where:'id=?',whereArgs:[row['id']]);
  await load();
 }
 Future<void> move(int index,int direction)async{
  final next=index+direction;if(next<0||next>=fields.length)return;
  final db=await openMZDatabase();final current=fields[index],other=fields[next];
  await db.update('order_template_fields',{'sort_order':next},where:'id=?',whereArgs:[current['id']]);
  await db.update('order_template_fields',{'sort_order':index},where:'id=?',whereArgs:[other['id']]);
  await load();
 }
 Future<void> remove(Map<String,Object?> row)async{
  final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Удалить поле?'),content:Text('Поле «${row['label']}» будет удалено из конструктора. Сохранённые значения в заказах останутся в данных, но больше не будут отображаться.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Удалить'))]));
  if(yes!=true)return;
  final db=await openMZDatabase();
  await db.delete('order_template_fields',where:'id=?',whereArgs:[row['id']]);
  await load();
 }
 Future<void> removeBlock(Map<String,Object?> row)async{
  final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Удалить блок?'),content:Text('Удалить блок «${row['label']}» из структуры карточки?'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Удалить'))]));
  if(yes!=true)return;
  final db=await openMZDatabase();await db.delete('order_card_blocks',where:'id=?',whereArgs:[row['id']]);await load();
 }
 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(title:const Text('Настройка карточки заказа')),
  body:ListView(
   padding:const EdgeInsets.all(14),
   children:[
    const Text('Блоки карточки',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold)),
    const Padding(padding:EdgeInsets.symmetric(vertical:8),child:Text('Меняйте порядок блоков и скрывайте те, которые сейчас не нужны.')),
    ...blocks.asMap().entries.map((entry){final index=entry.key;final row=entry.value;return Card(child:ListTile(leading:const Icon(Icons.drag_handle),title:Text((row['label']??'').toString()),trailing:MediaQuery.sizeOf(context).width<430?Row(mainAxisSize:MainAxisSize.min,children:[Switch(value:(row['visible'] as int? ?? 1)==1,onChanged:(v)=>toggleBlock(row,v)),PopupMenuButton<String>(tooltip:'Действия с блоком',onSelected:(v){if(v=='up')moveBlock(index,-1);if(v=='down')moveBlock(index,1);if(v=='delete')removeBlock(row);},itemBuilder:(c)=>[PopupMenuItem(value:'up',enabled:index>0,child:const Text('Переместить выше')),PopupMenuItem(value:'down',enabled:index<blocks.length-1,child:const Text('Переместить ниже')),const PopupMenuItem(value:'delete',child:Text('Удалить'))])]):Wrap(spacing:0,children:[IconButton(tooltip:'Выше',onPressed:index==0?null:()=>moveBlock(index,-1),icon:const Icon(Icons.arrow_upward,size:18)),IconButton(tooltip:'Ниже',onPressed:index==blocks.length-1?null:()=>moveBlock(index,1),icon:const Icon(Icons.arrow_downward,size:18)),Switch(value:(row['visible'] as int? ?? 1)==1,onChanged:(v)=>toggleBlock(row,v)),IconButton(tooltip:'Удалить блок',onPressed:()=>removeBlock(row),icon:const Icon(Icons.delete_outline))])));}),
    const Divider(height:28),
    const Text('Стандартные поля заказа',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold)),
    const Padding(padding:EdgeInsets.symmetric(vertical:8),child:Text('Настройка системных полей: названия, видимость и обязательность. Финансовые поля остаются связанными с расчётами.')),
    ...['Основное','Финансы','Дополнительно'].expand((section)=>[
     Padding(padding:const EdgeInsets.only(top:10,bottom:4),child:Text(section,style:TextStyle(fontWeight:FontWeight.bold,color:Theme.of(context).colorScheme.primary))),
     ...standardFields.where((f)=>f['section']==section).map((f)=>Card(child:ListTile(
      leading:Icon(f['section']=='Финансы'?Icons.calculate_outlined:Icons.tune),
      title:Text('${f['label']}'),
      subtitle:Text('${f['key']} · ${f['visible']==true?'В форме':'Скрыто'} · ${f['required']==true?'Обязательно':'Необязательно'}'),
      trailing:IconButton(tooltip:'Настроить поле',onPressed:()=>editStandardField(f),icon:const Icon(Icons.edit_outlined)),
     )))
    ]),
    const Divider(height:28),
    const Text('Пользовательские поля заказа',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold)),
    const Padding(
     padding:EdgeInsets.symmetric(vertical:8),
     child:Text('Здесь настраивается шаблон карточки заказа: добавляйте собственные поля, меняйте названия и типы данных, скрывайте ненужные поля и задавайте порядок. Значения сохраняются отдельно в каждом заказе.'),
    ),
    ...fields.asMap().entries.map((entry){
     final index=entry.key;final row=entry.value;
     final visible=(row['visible'] as int? ?? 1)==1;
     final type=(row['type']??'text').toString();
     return Card(child:ListTile(
      leading:const Icon(Icons.drag_handle),
      title:Text((row['label']??'').toString()),
      subtitle:Text(type=='number'?'Число':type=='date'?'Дата':'Текст'),
      trailing:MediaQuery.sizeOf(context).width<430
       ?Row(mainAxisSize:MainAxisSize.min,children:[
        Switch(value:visible,onChanged:(value)=>toggle(row,value)),
        PopupMenuButton<String>(tooltip:'Действия с полем',onSelected:(v){if(v=='up')move(index,-1);if(v=='down')move(index,1);if(v=='edit')edit(row);if(v=='delete')remove(row);},itemBuilder:(c)=>[
         PopupMenuItem(value:'up',enabled:index>0,child:const Text('Переместить выше')),
         PopupMenuItem(value:'down',enabled:index<fields.length-1,child:const Text('Переместить ниже')),
         const PopupMenuItem(value:'edit',child:Text('Изменить')),
         const PopupMenuItem(value:'delete',child:Text('Удалить')),
        ]),
       ])
       :Wrap(spacing:0,children:[
        IconButton(tooltip:'Выше',onPressed:index==0?null:()=>move(index,-1),icon:const Icon(Icons.arrow_upward,size:18)),
        IconButton(tooltip:'Ниже',onPressed:index==fields.length-1?null:()=>move(index,1),icon:const Icon(Icons.arrow_downward,size:18)),
        Switch(value:visible,onChanged:(value)=>toggle(row,value)),
        IconButton(tooltip:'Изменить',onPressed:()=>edit(row),icon:const Icon(Icons.edit_outlined)),
        IconButton(tooltip:'Удалить',onPressed:()=>remove(row),icon:const Icon(Icons.delete_outline)),
       ]),
     ));
    }),
    const SizedBox(height:12),
    FilledButton.icon(onPressed:()=>edit(),icon:const Icon(Icons.add),label:const Text('Добавить поле')),
   ],
  ),
 );
}

class OrderForm extends StatefulWidget{final Map<String,Object?>? order;final Map<String,Object?>? client;final Map<String,Object?>? copyFrom;const OrderForm({super.key,this.order,this.client,this.copyFrom});@override State<OrderForm> createState()=>_OrderFormState();}
class _OrderFormState extends State<OrderForm>{
 final number=TextEditingController(),customer=TextEditingController(),address=TextEditingController(),area=TextEditingController(),rate=TextEditingController(),fixed=TextEditingController(),contract=TextEditingController(),percent=TextEditingController(),measurement=TextEditingController(),penalty=TextEditingController(),paid=TextEditingController(),note=TextEditingController();
 Uint8List? cover;String coverName='';int? selectedClientId;
 List<Map<String,Object?>> templateFields=[];final Map<int,TextEditingController> customControllers={};Map<String,Map<String,Object?>> standardConfig={};
 bool fieldShown(String key)=>standardConfig[key]?['visible']!=false;
 String fieldLabel(String key,String fallback)=>(standardConfig[key]?['label']??fallback).toString();
 String calc='none';String status='created';DateTime accepted=DateTime.now(),completed=DateTime.now();
 @override void initState(){super.initState();loadTemplateFields();if(widget.client!=null){selectedClientId=widget.client!['id'] as int?;customer.text=(widget.client!['name']??'').toString();address.text=(widget.client!['address']??'').toString();}final r=widget.order??widget.copyFrom;if(r!=null){try{final raw=jsonDecode((r['custom_data']??'{}').toString()) as Map<String,dynamic>;for(final e in raw.entries){final id=int.tryParse(e.key);if(id!=null)customControllers[id]=TextEditingController(text:'${e.value??''}');}}catch(_){}selectedClientId=r['client_id'] as int?;cover=r['cover'] as Uint8List?;coverName=(r['cover_name']??'').toString();number.text='${r['number']??''}';customer.text='${r['customer']??''}';address.text='${r['address']??''}';area.text='${r['area']??''}';rate.text='${r['rate']??''}';fixed.text='${r['fixed_amount']??''}';contract.text='${r['contract_amount']??''}';percent.text='${r['percent_rate']??''}';calc=(r['calculation_type']??'none').toString();status=(r['status']??'work').toString();measurement.text='${r['measurement_price']??0}';penalty.text='${r['penalty']??0}';paid.text='${widget.copyFrom==null?(r['advances_paid']??0):0}';note.text='${r['note']??''}';accepted=widget.copyFrom==null?dateFormat.parse((r['accepted']??dateFormat.format(DateTime.now())).toString()):DateTime.now();completed=widget.copyFrom==null?dateFormat.parse((r['completed']??dateFormat.format(DateTime.now())).toString()):DateTime.now();if(widget.copyFrom!=null){number.clear();status='created';measurement.clear();penalty.clear();}}}
 Future<void> loadTemplateFields()async{final db=await openMZDatabase();final rows=await db.query('order_template_fields',where:'visible=1',orderBy:'sort_order,id');final prefs=await SharedPreferences.getInstance();final raw=prefs.getString('mz_order_standard_fields_v1');final config=<String,Map<String,Object?>>{};if(raw!=null){try{for(final row in (jsonDecode(raw) as List).cast<Map>()){config[row['key'].toString()]=Map<String,Object?>.from(row);}}catch(_){}}if(!mounted)return;setState((){standardConfig=config;templateFields=rows;for(final f in rows){final id=f['id'] as int;customControllers.putIfAbsent(id,()=>TextEditingController());}});}
 @override void dispose(){for(final c in [number,customer,address,area,rate,fixed,contract,percent,measurement,penalty,paid,note,...customControllers.values]){c.dispose();}super.dispose();}
 Future<void> addClientToDirectory()async{
  final name=TextEditingController(),phone=TextEditingController(),clientAddress=TextEditingController(),clientNote=TextEditingController();
  final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Новый клиент'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
   TextField(controller:name,decoration:const InputDecoration(labelText:'Имя / название')),
   TextField(controller:phone,keyboardType:TextInputType.phone,decoration:const InputDecoration(labelText:'Телефон')),
   TextField(controller:clientAddress,decoration:const InputDecoration(labelText:'Адрес')),
   TextField(controller:clientNote,decoration:const InputDecoration(labelText:'Примечание')),
  ])),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Добавить'))]));
  if(ok==true&&name.text.trim().isNotEmpty){
   final db=await openMZDatabase();
   final id=await db.insert('clients',{'name':name.text.trim(),'phone':phone.text.trim(),'address':clientAddress.text.trim(),'note':clientNote.text.trim()});
   if(mounted)setState(()=>selectedClientId=id);
   customer.text=name.text.trim();address.text=clientAddress.text.trim();
  }
  name.dispose();phone.dispose();clientAddress.dispose();clientNote.dispose();
 }
 Future<void> pickCover()async{final p=await FilePicker.platform.pickFiles(type:FileType.image,withData:true);if(p!=null&&p.files.single.bytes!=null)setState((){cover=p.files.single.bytes;coverName=p.files.single.name;});}
 Future<void> pick(bool a)async{final d=await showDatePicker(context:context,initialDate:a?accepted:completed,firstDate:DateTime(2000),lastDate:DateTime(2100));if(d!=null)setState(()=>a?accepted=d:completed=d);}
 Widget field(TextEditingController c,String label)=>TextField(controller:c,keyboardType:const TextInputType.numberWithOptions(decimal:true),onTap:(){c.selection=TextSelection(baseOffset:0,extentOffset:c.text.length);},decoration:InputDecoration(labelText:label));
 double get work=>calc=='fixed'?parse(fixed.text):calc=='percent'?parse(contract.text)*parse(percent.text)/100:calc=='area'?parse(area.text)*parse(rate.text):0;
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(widget.order==null?'Новый заказ':'Редактировать заказ')),body:ListView(padding:const EdgeInsets.all(16),children:[
  Card(child:ListTile(leading:cover==null?const CircleAvatar(child:Icon(Icons.image_outlined)):ClipRRect(borderRadius:BorderRadius.circular(8),child:Image.memory(cover!,width:52,height:52,fit:BoxFit.cover)),title:const Text('Обложка заказа'),subtitle:Text(coverName.isEmpty?'Добавить изображение':coverName,maxLines:1,overflow:TextOverflow.ellipsis),trailing:IconButton(visualDensity:VisualDensity.compact,onPressed:pickCover,icon:const Icon(Icons.photo_camera_back_outlined)),onTap:pickCover)),
  if(fieldShown('number'))TextField(controller:number,decoration:InputDecoration(labelText:fieldLabel('number','Номер заказа (можно заполнить позже)'))),if(fieldShown('customer'))FutureBuilder<List<Map<String,Object?>>>(future:openMZDatabase().then((db)=>db.query('clients',orderBy:'name COLLATE NOCASE')),builder:(context,snapshot){if(snapshot.connectionState==ConnectionState.waiting)return const LinearProgressIndicator();final names=snapshot.data??[];final validIds=names.map((r)=>r['id'] as int).toSet();final selected=validIds.contains(selectedClientId)?selectedClientId:null;return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[if(selected==null)TextField(controller:customer,decoration:const InputDecoration(labelText:'Заказчик (необязательно)')),if(names.isNotEmpty)DropdownButtonFormField<int>(isExpanded:true,value:selected,decoration:const InputDecoration(labelText:'Заказчик из справочника «Клиенты»'),items:names.map((r)=>DropdownMenuItem<int>(value:r['id'] as int,child:Text(r['name'] as String,overflow:TextOverflow.ellipsis))).toList(),onChanged:(v){final client=names.firstWhere((r)=>r['id']==v);setState((){selectedClientId=v;customer.text=(client['name']??'').toString();address.text=(client['address']??'').toString();});})else const Padding(padding:EdgeInsets.symmetric(vertical:10),child:Text('В справочнике пока нет клиентов. Добавьте первого клиента.')),Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:addClientToDirectory,icon:const Icon(Icons.person_add_alt_1),label:const Text('Новый клиент')))]);}),if(fieldShown('address'))TextField(controller:address,decoration:InputDecoration(labelText:fieldLabel('address','Адрес объекта'))),
  if(fieldShown('accepted'))ListTile(title:Text(fieldLabel('accepted','Дата принятия')),subtitle:Text(dateFormat.format(accepted)),onTap:()=>pick(true)),if(fieldShown('completed'))ListTile(title:Text(fieldLabel('completed','Дата выполнения')),subtitle:Text(dateFormat.format(completed)),onTap:()=>pick(false)),
  if(fieldShown('status'))... [const SizedBox(height:8),Text(fieldLabel('status','Статус заказа')),DropdownButtonFormField<String>(isExpanded:true,value:status,decoration:const InputDecoration(labelText:'Выберите этап заказа'),items:const[DropdownMenuItem(value:'created',child:Text('Создан')),DropdownMenuItem(value:'unprocessed',child:Text('Не обработан')),DropdownMenuItem(value:'work',child:Text('В работе')),DropdownMenuItem(value:'done',child:Text('Выполнен')),DropdownMenuItem(value:'cancelled',child:Text('Отменён'))],onChanged:(v)=>setState(()=>status=v??'created'))],if(fieldShown('calculation'))... [const SizedBox(height:12),Text(fieldLabel('calculation','Способ расчёта')),LayoutBuilder(builder:(context,constraints)=>constraints.maxWidth<390?DropdownButtonFormField<String>(isExpanded:true,initialValue:calc,decoration:const InputDecoration(labelText:'Выберите способ расчёта'),items:const[DropdownMenuItem(value:'none',child:Text('Заполнить позже')),DropdownMenuItem(value:'area',child:Text('По квадратуре, м²')),DropdownMenuItem(value:'fixed',child:Text('Фиксированная оплата')),DropdownMenuItem(value:'percent',child:Text('Процент от договора'))],onChanged:(v)=>setState(()=>calc=v??'none')):SegmentedButton<String>(segments:const[ButtonSegment(value:'none',label:Text('Позже')),ButtonSegment(value:'area',label:Text('По м²')),ButtonSegment(value:'fixed',label:Text('Фикс.')),ButtonSegment(value:'percent',label:Text('Процент'))],selected:{calc},onSelectionChanged:(v)=>setState(()=>calc=v.first)))],
  if(calc=='none')const Padding(padding:EdgeInsets.symmetric(vertical:10),child:Text('Расчёт можно заполнить позже — заказ уже можно сохранить.')),
  if(calc=='area')... [if(fieldShown('area'))field(area,fieldLabel('area','Площадь, м²')),if(fieldShown('rate'))field(rate,fieldLabel('rate','Цена за м², ₽'))],if(calc=='fixed'&&fieldShown('fixed'))field(fixed,fieldLabel('fixed','Фиксированная оплата, ₽')),if(calc=='percent')... [if(fieldShown('contract'))field(contract,fieldLabel('contract','Полная сумма заказа клиента, ₽')),if(fieldShown('percent'))field(percent,fieldLabel('percent','Ваш процент, %'))],
  if(calc!='none')... [Card(child:ListTile(title:const Text('Оплата за работу'),trailing:Text(money(work)))),if(fieldShown('measurement'))field(measurement,fieldLabel('measurement','Доход за замер, ₽')),if(fieldShown('penalty'))field(penalty,fieldLabel('penalty','Штраф, ₽')),if(fieldShown('paid'))field(paid,fieldLabel('paid','Получено авансами и оплатами, ₽'))],if(fieldShown('note'))field(note,fieldLabel('note','Комментарий')),
  if(templateFields.isNotEmpty)const Padding(padding:EdgeInsets.only(top:18,bottom:4),child:Text('Дополнительные поля',style:TextStyle(fontSize:16,fontWeight:FontWeight.bold))),
  ...templateFields.map((f){final id=f['id'] as int;final c=customControllers.putIfAbsent(id,()=>TextEditingController());final type=(f['type']??'text').toString();return Padding(padding:const EdgeInsets.only(top:8),child:TextField(controller:c,keyboardType:type=='number'?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,onTap:()async{if(type=='number'){c.selection=TextSelection(baseOffset:0,extentOffset:c.text.length);}else if(type=='date'){final d=await showDatePicker(context:context,initialDate:DateTime.now(),firstDate:DateTime(2000),lastDate:DateTime(2100));if(d!=null)c.text=dateFormat.format(d);}},decoration:InputDecoration(labelText:f['label'] as String,prefixIcon:Icon(type=='number'?Icons.numbers_outlined:type=='date'?Icons.calendar_today_outlined:Icons.edit_outlined)),readOnly:type=='date'));}),
  const SizedBox(height:20),FilledButton(onPressed:()async{
   if((calc=='area'&&((area.text.trim().isNotEmpty&&parse(area.text)<0)||(rate.text.trim().isNotEmpty&&parse(rate.text)<0)))||(calc=='fixed'&&parse(fixed.text)<0)||(calc=='percent'&&(parse(contract.text)<0||parse(percent.text)<0||parse(percent.text)>100))||parse(paid.text)<0||parse(penalty.text)<0||parse(measurement.text)<0){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Проверьте введённые суммы')));return;}
   final db=await openMZDatabase();if(selectedClientId!=null){final selectedRows=await db.query('clients',where:'id=?',whereArgs:[selectedClientId],limit:1);if(selectedRows.isNotEmpty){final selectedClient=selectedRows.first;customer.text=(selectedClient['name']??'').toString();}else{selectedClientId=null;}}// Клиент необязателен: можно сохранить заказ с произвольным именем заказчика или без него.
   final values=<String,Object?>{'number':number.text.trim(),'customer':customer.text.trim(),'client_id':selectedClientId,'address':address.text.trim(),'accepted':dateFormat.format(accepted),'completed':dateFormat.format(completed),'calculation_type':calc,'area':parse(area.text),'rate':parse(rate.text),'fixed_amount':parse(fixed.text),'contract_amount':parse(contract.text),'percent_rate':parse(percent.text),'status':status,'measurement_price':parse(measurement.text),'penalty':parse(penalty.text),'advances_paid':parse(paid.text),'note':note.text.trim(),'cover':cover,'cover_name':coverName,'custom_data':jsonEncode({for(final e in customControllers.entries)e.key.toString():e.value.text})};
if(widget.order==null){final id=await db.insert('orders',values);if(number.text.trim().isEmpty){await db.update('orders',{'number':'${id.toString().padLeft(4,'0')}'},where:'id=?',whereArgs:[id]);}}else{await db.update('orders',values,where:'id=?',whereArgs:[widget.order!['id']]);}if(mounted)Navigator.pop(context,true);
  },child:Text(widget.order==null?'Сохранить заказ':'Сохранить изменения'))
 ]));
}

class OrderDetails extends StatefulWidget {
 final Map<String,Object?> order;
 const OrderDetails({super.key,required this.order});
 @override State<OrderDetails> createState()=>_OrderDetailsState();
}
class _OrderDetailsState extends State<OrderDetails> {
 Widget _detailLine(String label,String value,{bool highlight=false})=>LayoutBuilder(builder:(context,constraints){final style=TextStyle(fontWeight:FontWeight.bold,color:highlight?Theme.of(context).colorScheme.primary:null);return Padding(padding:const EdgeInsets.symmetric(vertical:5),child:constraints.maxWidth<300?Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(label,style:TextStyle(fontWeight:highlight?FontWeight.bold:FontWeight.normal)),const SizedBox(height:2),Text(value,style:style,maxLines:2,overflow:TextOverflow.ellipsis)]):Row(children:[Expanded(child:Text(label,style:TextStyle(fontWeight:highlight?FontWeight.bold:FontWeight.normal),maxLines:2,overflow:TextOverflow.ellipsis)),const SizedBox(width:8),Flexible(child:Text(value,style:style,maxLines:2,overflow:TextOverflow.ellipsis,textAlign:TextAlign.end))]));});

 List<Map<String,Object?>> files=[],messages=[];List<Map<String,Object?>> cardBlocks=[];
 late Map<String,Object?> currentOrder;
 final message=TextEditingController();
 int get orderId=>widget.order['id'] as int;
 @override void initState(){super.initState();currentOrder=Map<String,Object?>.from(widget.order);load();}
 @override void dispose(){message.dispose();super.dispose();}
 Future<void> load()async{final db=await openMZDatabase();final latest=await db.query('orders',where:'id=?',whereArgs:[orderId],limit:1);final f=await db.query('order_files',where:'order_id=?',whereArgs:[orderId],orderBy:'id DESC');final m=await db.query('order_messages',where:'order_id=?',whereArgs:[orderId],orderBy:'id DESC');final b=await db.query('order_card_blocks',orderBy:'sort_order,id');Map<String,Object?>? refreshed;if(latest.isNotEmpty){refreshed=Map<String,Object?>.from(latest.first);final clientId=refreshed['client_id'];if(clientId is int){final linked=await db.query('clients',where:'id=?',whereArgs:[clientId],limit:1);if(linked.isNotEmpty){final client=linked.first;if((refreshed['customer']??'').toString().trim().isEmpty)refreshed['customer']=client['name'];if((refreshed['address']??'').toString().trim().isEmpty)refreshed['address']=client['address'];}}}if(mounted)setState((){if(refreshed!=null)currentOrder=refreshed;files=f;messages=m;cardBlocks=b;});}
 List<Widget> _orderedCardBlocks(){
  final widgets=<String,Widget>{
   'summary':Card(child:ListTile(title:Text({'created':'Создан','unprocessed':'Не обработан','work':'В работе','done':'Выполнен','cancelled':'Отменён'}[(currentOrder['status']??'work').toString()]??'В работе'),subtitle:Text('Заказчик: ${(currentOrder['customer']??'Не указан').toString().isEmpty?'Не указан':currentOrder['customer']}'),trailing:const Icon(Icons.person_outline))),
   'finance':Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Text('Расчёт и оплата',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),const SizedBox(height:12),
    Row(children:[Expanded(child:_detailLine('Начислено',money(accrued(currentOrder)))),IconButton(tooltip:'Изменить сумму',onPressed:()=>editAmount(currentOrder['calculation_type']=='fixed'?'fixed_amount':currentOrder['calculation_type']=='percent'?'contract_amount':'rate',currentOrder['calculation_type']=='fixed'?'Фиксированная оплата':currentOrder['calculation_type']=='percent'?'Сумма договора':'Цена за м²'),icon:const Icon(Icons.edit_outlined,size:18))]),
    Row(children:[Expanded(child:_detailLine('Аванс',money(val(currentOrder['advances_paid'])))),IconButton(tooltip:'Изменить аванс',onPressed:()=>editAmount('advances_paid','Авансы и оплаты'),icon:const Icon(Icons.edit_outlined,size:18))]),
    Row(children:[Expanded(child:_detailLine('Доход за замер',money(val(currentOrder['measurement_price'])))),IconButton(onPressed:()=>editAmount('measurement_price','Доход за замер'),icon:const Icon(Icons.edit_outlined,size:18))]),
    Row(children:[Expanded(child:_detailLine('Штраф',money(val(currentOrder['penalty'])))),IconButton(onPressed:()=>editAmount('penalty','Штраф'),icon:const Icon(Icons.edit_outlined,size:18))]),
    Align(alignment:Alignment.centerRight,child:TextButton.icon(onPressed:addPayment,icon:const Icon(Icons.add),label:const Text('Добавить оплату'))),
    const Divider(height:22),_detailLine('Остаток к выплате',money(debt(currentOrder)),highlight:true),
   ]))),
   'details':Card(child:Column(children:[
    ListTile(title:const Text('Информация о заказе'),subtitle:Text('${currentOrder['address']??'Адрес не указан'}\\nПринят: ${currentOrder['accepted']??''} · Выполнение: ${currentOrder['completed']??''}'),isThreeLine:true),
    if((currentOrder['note']??'').toString().isNotEmpty)ListTile(title:const Text('Комментарий'),subtitle:Text('${currentOrder['note']}')),
   ])),
   'attachments':Card(child:Column(children:[
    ListTile(title:const Text('Файлы и сообщения'),trailing:Text('${files.length+messages.length}',style:TextStyle(color:Theme.of(context).colorScheme.primary,fontWeight:FontWeight.bold))),
    if(files.isNotEmpty)SizedBox(height:94,child:ListView(scrollDirection:Axis.horizontal,padding:const EdgeInsets.symmetric(horizontal:12),children:files.take(5).map((f)=>Padding(padding:const EdgeInsets.only(right:8),child:InkWell(onTap:()=>previewAttachment(f),child:Container(width:82,decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(12)),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[_fileThumbnail(f,size:48),Padding(padding:const EdgeInsets.all(5),child:Text(f['name'] as String,maxLines:2,overflow:TextOverflow.ellipsis,textAlign:TextAlign.center,style:const TextStyle(fontSize:10)))]))))).toList())),
    Builder(builder:(tabContext)=>Padding(padding:const EdgeInsets.all(10),child:Row(children:[Expanded(child:OutlinedButton.icon(onPressed:()=>DefaultTabController.of(tabContext).animateTo(1),icon:const Icon(Icons.attach_file),label:const Text('Файлы'))),const SizedBox(width:8),Expanded(child:FilledButton.icon(onPressed:()=>DefaultTabController.of(tabContext).animateTo(2),icon:const Icon(Icons.chat_bubble_outline),label:const Text('Открыть чат')))])))
   ])),
  };
  final ordered=cardBlocks.where((b)=>(b['visible'] as int? ?? 1)==1).map((b)=>widgets[b['block_key']]).whereType<Widget>().toList();
  if(cardBlocks.isEmpty)return widgets.values.toList();
  return ordered;
 }
 Future<void> editAmount(String field,String title)async{final controller=TextEditingController();final current=val(currentOrder[field]);final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text(title),content:TextField(controller:controller,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:'Новое значение',helperText:'Сейчас: ${money(current)} · оставьте пустым, чтобы не менять',suffixText:'₽')),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Сохранить'))]));final entered=controller.text.trim();final n=parse(entered);controller.dispose();if(ok!=true||entered.isEmpty||n<0)return;final old=val(currentOrder[field]);final db=await openMZDatabase();await db.update('orders',{field:n},where:'id=?',whereArgs:[orderId]);if(field=='advances_paid'&&n!=old){await db.insert('financial_transactions',{'order_id':orderId,'type':n>old?'payment':'expense','date':dateFormat.format(DateTime.now()),'amount':(n-old).abs(),'note':'Корректировка суммы в карточке заказа'});}await load();}
 Future<void> closeOrder()async{
  final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
   title:const Text('Завершить заказ?'),
   content:Text('Заказ №${currentOrder['number']??'—'} будет переведён в статус «Выполнен».'),
   actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Завершить'))],
  ));
  if(yes!=true)return;
  final db=await openMZDatabase();
  await db.update('orders',{'status':'done','completed':dateFormat.format(DateTime.now())},where:'id=?',whereArgs:[orderId]);
  await load();
 }
 Future<void> addPayment()async{final controller=TextEditingController();final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Добавить оплату'),content:TextField(controller:controller,keyboardType:const TextInputType.numberWithOptions(decimal:true),onTap:(){controller.selection=TextSelection(baseOffset:0,extentOffset:controller.text.length);},decoration:const InputDecoration(labelText:'Сумма, ₽')),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Добавить'))]));final n=parse(controller.text);controller.dispose();if(ok!=true||n<=0)return;final db=await openMZDatabase();await db.update('orders',{'advances_paid':val(currentOrder['advances_paid'])+n},where:'id=?',whereArgs:[orderId]);await db.insert('financial_transactions',{'order_id':orderId,'type':'payment','date':dateFormat.format(DateTime.now()),'amount':n,'note':'Оплата из карточки заказа'});await load();}
 Future<void> addFiles()async{
  final picked=await FilePicker.platform.pickFiles(allowMultiple:true,withData:true,type:FileType.any);
  if(picked==null)return;
  final db=await openMZDatabase();
  for(final file in picked.files){final bytes=file.bytes;if(bytes==null)continue;await db.insert('order_files',{'order_id':orderId,'name':file.name,'mime':file.extension,'size':file.size,'data':bytes,'added_at':DateTime.now().toIso8601String()});}
  await load();
 }
 Future<void> previewAttachment(Map<String,Object?> item)async{
  final name=(item['name'] as String).toLowerCase();
  final bytes=item['data'] as Uint8List;
  if(RegExp(r'\.(jpg|jpeg|png|gif|webp)$').hasMatch(name)){
   await showDialog(context:context,builder:(c)=>Dialog(child:Column(mainAxisSize:MainAxisSize.min,children:[
    Padding(padding:const EdgeInsets.all(12),child:Text(item['name'] as String,style:const TextStyle(fontWeight:FontWeight.bold))),
    SizedBox(height:MediaQuery.of(context).size.height*.65,child:InteractiveViewer(child:Image.memory(bytes,fit:BoxFit.contain))),
    TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Закрыть'))
   ])));
   return;
  }
  if(name.endsWith('.txt')){
   await showDialog(context:context,builder:(c)=>AlertDialog(title:Text(item['name'] as String),content:SingleChildScrollView(child:SelectableText(String.fromCharCodes(bytes))),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Закрыть'))]));
   return;
  }
  if(mounted){
   await Navigator.push(context,MaterialPageRoute(builder:(_)=>MZDocumentPreviewPage(
    fileName:item['name'] as String,
    bytes:bytes,
    fileId:item['id'] as int,
   )));
  }
 }
 Future<void> openAttachment(Map<String,Object?> item)async{
  final dir=await getTemporaryDirectory();
  final safe=(item['name'] as String).replaceAll(RegExp(r'[^a-zA-Z0-9._-]'),'_');
  final file=File(path.join(dir.path,'mz_'+item['id'].toString()+'_'+safe));
  await file.writeAsBytes(item['data'] as List<int>,flush:true);
  await OpenFilex.open(file.path);
 }
 Future<void> removeFile(int id)async{final db=await openMZDatabase();await db.delete('order_files',where:'id=?',whereArgs:[id]);await load();}
 Future<void> editMessage(Map<String,Object?> item)async{
  final controller=TextEditingController(text:(item['text']??'').toString());
  final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
   title:const Text('Изменить комментарий'),
   content:TextField(controller:controller,minLines:2,maxLines:6,decoration:const InputDecoration(labelText:'Комментарий',border:OutlineInputBorder())),
   actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Сохранить'))],
  ));
  final value=controller.text.trim();controller.dispose();
  if(ok!=true||value.isEmpty)return;
  final db=await openMZDatabase();
  await db.update('order_messages',{'text':value},where:'id=? AND order_id=?',whereArgs:[item['id'],orderId]);
  await load();
 }
 Future<void> deleteMessage(Map<String,Object?> item)async{
  final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Удалить комментарий?'),content:const Text('Комментарий будет удалён из истории заказа и клиента.'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Удалить'))]));
  if(ok!=true)return;final db=await openMZDatabase();await db.delete('order_messages',where:'id=? AND order_id=?',whereArgs:[item['id'],orderId]);await load();
 }
 Future<void> sendMessage()async{final text=message.text.trim();if(text.isEmpty)return;final db=await openMZDatabase();await db.insert('order_messages',{'order_id':orderId,'text':text,'created_at':DateTime.now().toIso8601String()});message.clear();await load();}
 @override Widget build(BuildContext context)=>DefaultTabController(length:3,child:Scaffold(
  appBar:AppBar(title:Text('Заказ №${widget.order['number']}'),actions:[if((currentOrder['status']??'work')!='done'&&(currentOrder['status']??'work')!='cancelled')IconButton(tooltip:'Быстро закрыть заказ',onPressed:closeOrder,icon:const Icon(Icons.check_circle_outline)),IconButton(tooltip:'Редактировать заказ',onPressed:()async{final ok=await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>OrderForm(order:currentOrder)));if(ok==true&&mounted)await load();},icon:const Icon(Icons.edit_outlined))],bottom:const TabBar(tabs:[Tab(text:'Заказ'),Tab(text:'Файлы'),Tab(text:'Комментарии')])),
  body:TabBarView(children:[
   ListView(padding:const EdgeInsets.all(16),children:[
    if(currentOrder['cover']!=null)ClipRRect(borderRadius:BorderRadius.circular(16),child:Image.memory(currentOrder['cover'] as Uint8List,height:170,width:double.infinity,fit:BoxFit.cover)),
    ..._orderedCardBlocks(),
   ]),
   Column(children:[Padding(padding:const EdgeInsets.all(12),child:Row(children:[const Expanded(child:Text('Документы и изображения')),FilledButton.icon(onPressed:addFiles,icon:const Icon(Icons.attach_file),label:const Text('Добавить'))])),Expanded(child:files.isEmpty?const Center(child:Text('Файлов пока нет')):ListView(children:files.map((f)=>Card(child:ListTile(leading:_fileThumbnail(f,size:54),title:Text(f['name'] as String),subtitle:Text('${_sizeText(val(f['size']))} · ${DateFormat('dd.MM.yyyy HH:mm').format(DateTime.parse(f['added_at'] as String))}'),onTap:()=>previewAttachment(f),trailing:IconButton(icon:const Icon(Icons.delete_outline),onPressed:()=>removeFile(f['id'] as int))))).toList()))]),
   Column(children:[
   Expanded(child:messages.isEmpty?const Center(child:Text('Комментариев пока нет')):ListView(padding:const EdgeInsets.all(12),reverse:true,children:messages.map((m)=>Align(alignment:Alignment.centerLeft,child:Card(child:Padding(padding:const EdgeInsets.fromLTRB(12,10,4,10),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(m['text'] as String),const SizedBox(height:4),Text(DateFormat('dd.MM.yyyy HH:mm').format(DateTime.parse(m['created_at'] as String)),style:Theme.of(context).textTheme.labelSmall)])),
    PopupMenuButton<String>(tooltip:'Действия с комментарием',padding:EdgeInsets.zero,onSelected:(v){if(v=='edit')editMessage(m);if(v=='delete')deleteMessage(m);},itemBuilder:(_)=>const [PopupMenuItem(value:'edit',child:ListTile(dense:true,leading:Icon(Icons.edit_outlined),title:Text('Изменить'))),PopupMenuItem(value:'delete',child:ListTile(dense:true,leading:Icon(Icons.delete_outline),title:Text('Удалить')))],),
   ]))))).toList())),
   SafeArea(child:Padding(padding:const EdgeInsets.all(8),child:Row(children:[Expanded(child:TextField(controller:message,minLines:1,maxLines:4,decoration:const InputDecoration(hintText:'Добавить комментарий',border:OutlineInputBorder()))),IconButton(tooltip:'Добавить комментарий',onPressed:sendMessage,icon:const Icon(Icons.send))])))
  ]),
  ])
 ));
 bool _isImageFile(String name)=>RegExp(r'\.(jpg|jpeg|png|gif|webp|bmp|heic)$',caseSensitive:false).hasMatch(name);
 Widget _fileThumbnail(Map<String,Object?> item,{double size=54}){
  final name=(item['name']??'').toString();
  final data=item['data'];
  if(_isImageFile(name)&&data is Uint8List){
   return ClipRRect(
    borderRadius:BorderRadius.circular(10),
    child:SizedBox(
     width:size,height:size,
     child:Image.memory(data,fit:BoxFit.cover,errorBuilder:(_,__,___)=>Container(
      color:Theme.of(context).colorScheme.surfaceContainerHighest,
      child:const Icon(Icons.broken_image_outlined),
     )),
    ),
   );
  }
  return Container(
   width:size,height:size,
   decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(10)),
   child:Icon(_fileIcon(name),size:size*.48,color:Theme.of(context).colorScheme.primary),
  );
 }
 IconData _fileIcon(String name){
  final n=name.toLowerCase();
  if(n.endsWith('.pdf'))return Icons.picture_as_pdf;
  if(_isImageFile(n))return Icons.image;
  if(RegExp(r'\.(xls|xlsx|csv)$').hasMatch(n))return Icons.table_chart;
  if(RegExp(r'\.(doc|docx|txt|odt)$').hasMatch(n))return Icons.description;
  if(RegExp(r'\.(ppt|pptx|odp)$').hasMatch(n))return Icons.slideshow;
  return Icons.insert_drive_file;
 }
 String _sizeText(double bytes)=>bytes<1024?'${bytes.round()} Б':bytes<1048576?'${(bytes/1024).toStringAsFixed(1)} КБ':'${(bytes/1048576).toStringAsFixed(1)} МБ';
}


class MZSearchDelegate extends SearchDelegate<void> {
  final List<Map<String,Object?>> orders, clients, transactions, files, messages;
  final Future<void> Function(Map<String,Object?>) onOrder;
  final Future<void> Function(Map<String,Object?>) onClient;

  MZSearchDelegate({
    required this.orders,
    required this.clients,
    required this.transactions,
    required this.files,
    required this.messages,
    required this.onOrder,
    required this.onClient,
  });

  @override
  String get searchFieldLabel => 'Поиск по всем разделам';

  @override
  List<Widget>? buildActions(BuildContext context) => [
    IconButton(onPressed: () => query = '', icon: const Icon(Icons.clear)),
  ];

  @override
  Widget? buildLeading(BuildContext context) => IconButton(
    onPressed: () => close(context, null),
    icon: const Icon(Icons.arrow_back),
  );

  @override
  Widget buildResults(BuildContext context) => _results();

  @override
  Widget buildSuggestions(BuildContext context) => _results();

  Widget _results() {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      return const Center(
        child: Text('Введите номер заказа, клиента, сумму или слово из комментария'),
      );
    }
    final matchingOrders = orders.where((r) =>
      ['number','customer','address','note','accepted','completed','status','area','rate','fixed_amount','contract_amount','advances_paid']
        .any((k) => (r[k] ?? '').toString().toLowerCase().contains(q)) ||
      money(accrued(r)).toLowerCase().contains(q) ||
      money(debt(r)).toLowerCase().contains(q)
    ).toList();
    final matchingClients = clients.where((r) =>
      ['name','phone','address','note'].any((k) => (r[k] ?? '').toString().toLowerCase().contains(q))
    ).toList();
    final matchingTransactions = transactions.where((r) =>
      ['type','date','amount','note'].any((k) => (r[k] ?? '').toString().toLowerCase().contains(q))
    ).toList();
    final matchingFiles = files.where((r) =>
      (r['name'] ?? '').toString().toLowerCase().contains(q)
    ).toList();
    final matchingMessages = messages.where((r) =>
      (r['text'] ?? '').toString().toLowerCase().contains(q)
    ).toList();

    return ListView(children: [
      if (matchingOrders.isNotEmpty) const ListTile(title: Text('Заказы')),
      ...matchingOrders.map((r) => ListTile(
        leading: const Icon(Icons.receipt_long),
        title: Text('Заказ №${r['number']}'),
        subtitle: Text('${r['customer']} · ${r['accepted'] ?? ''}'),
        onTap: () => onOrder(r),
      )),
      if (matchingClients.isNotEmpty) const ListTile(title: Text('Клиенты')),
      ...matchingClients.map((r) => ListTile(
        leading: const Icon(Icons.person_outline),
        title: Text(r['name'] as String),
        subtitle: Text((r['phone'] ?? '').toString()),
        onTap: () => onClient(r),
      )),
      if (matchingTransactions.isNotEmpty) const ListTile(title: Text('Финансы')),
      ...matchingTransactions.map((r) => ListTile(
        leading: const Icon(Icons.account_balance_wallet_outlined),
        title: Text('${r['type'] == 'payment' ? 'Поступление' : 'Выплата'} · ${money(val(r['amount']))}'),
        subtitle: Text('${r['date']} · ${r['note'] ?? ''}'),
      )),
      if (matchingFiles.isNotEmpty) const ListTile(title: Text('Файлы')),
      ...matchingFiles.map((r) => ListTile(
        leading: const Icon(Icons.attach_file),
        title: Text(r['name'] as String),
        subtitle: Text('Заказ №${r['order_id']}'),
        onTap: () {
          final match = orders.where((o) => o['id'] == r['order_id']).toList();
          if (match.isNotEmpty) onOrder(match.first);
        },
      )),
      if (matchingMessages.isNotEmpty) const ListTile(title: Text('Сообщения')),
      ...matchingMessages.map((r) => ListTile(
        leading: const Icon(Icons.chat_bubble_outline),
        title: Text((r['text'] as String).length > 80
          ? '${(r['text'] as String).substring(0, 80)}…'
          : r['text'] as String),
        subtitle: Text('Заказ №${r['order_id']}'),
        onTap: () {
          final match = orders.where((o) => o['id'] == r['order_id']).toList();
          if (match.isNotEmpty) onOrder(match.first);
        },
      )),
      if (matchingOrders.isEmpty && matchingClients.isEmpty &&
          matchingTransactions.isEmpty && matchingFiles.isEmpty &&
          matchingMessages.isEmpty)
        const Center(child: Padding(
          padding: EdgeInsets.all(30),
          child: Text('Ничего не найдено'),
        )),
    ]);
  }
}

class MZDocumentPreviewPage extends StatefulWidget {
  final String fileName;
  final Uint8List bytes;
  final int fileId;

  const MZDocumentPreviewPage({
    super.key,
    required this.fileName,
    required this.bytes,
    required this.fileId,
  });

  @override
  State<MZDocumentPreviewPage> createState() => _MZDocumentPreviewPageState();
}

class _MZDocumentPreviewPageState extends State<MZDocumentPreviewPage> {
  late final OfficeDocumentController controller;

  @override
  void initState() {
    super.initState();
    controller = OfficeDocumentController(
      viewOptions: const OfficeViewOptions(
        pagesScrollMode: OfficeScrollMode.continuousVertical,
        maxZoom: ZoomLevel.percent(500),
      ),
    );
    controller.load(DocumentSource.bytes(widget.bytes, fileName: widget.fileName));
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> openExternally() async {
    final dir = await getTemporaryDirectory();
    final safe = widget.fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final file = File(path.join(dir.path, 'mz_${widget.fileId}_$safe'));
    await file.writeAsBytes(widget.bytes, flush: true);
    await OpenFilex.open(file.path);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
      actions: [
        IconButton(
          tooltip: 'Открыть в другом приложении',
          onPressed: openExternally,
          icon: const Icon(Icons.open_in_new),
        ),
      ],
    ),
    body: OfficeDocumentView(controller: controller),
  );
}


class OrderStageListPage extends StatelessWidget {
 final String title; final List<String> statuses; final List<Map<String,Object?>> orders;
 final Future<void> Function(Map<String,Object?>) onOpen;
 final Future<void> Function([Map<String,Object?>?]) onEdit;
 final Future<void> Function() onSettings;
 const OrderStageListPage({super.key,required this.title,required this.statuses,required this.orders,required this.onOpen,required this.onEdit,required this.onSettings});
 @override Widget build(BuildContext context){
  final rows=orders.where((r)=>statuses.contains((r['status']??'work').toString())).toList();
  const names={'created':'Создан','unprocessed':'Не обработан','work':'В работе','done':'Выполнен','cancelled':'Отменён'};
  return Scaffold(appBar:AppBar(title:Text(title),actions:[IconButton(tooltip:'Настройки карточки',onPressed:onSettings,icon:const Icon(Icons.tune))]),
   body:rows.isEmpty?const Center(child:Text('Заказов на этом этапе пока нет')):ListView.builder(padding:const EdgeInsets.all(12),itemCount:rows.length,itemBuilder:(context,i){final r=rows[i];final st=(r['status']??'work').toString();return Card(child:LayoutBuilder(builder:(context,constraints){final compact=constraints.maxWidth<360;return InkWell(borderRadius:BorderRadius.circular(12),onTap:()=>onOpen(r),child:Padding(padding:EdgeInsets.symmetric(horizontal:compact?10:14,vertical:compact?10:12),child:Row(children:[CircleAvatar(radius:compact?17:20,child:Icon(Icons.home_work_outlined,size:compact?17:20)),const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text((r['customer']??'Без заказчика').toString(),maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w600)),const SizedBox(height:3),Text('Заказ №${r['number']??'—'} · ${names[st]??st}',maxLines:2,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.bodySmall)])),IconButton(visualDensity:VisualDensity.compact,tooltip:'Редактировать',onPressed:()=>onEdit(r),icon:const Icon(Icons.edit_outlined,size:20))])));}));}));
 }
}

class MZKanbanBoard extends StatefulWidget {
 final List<Map<String,Object?>> orders;
 final Future<void> Function(Map<String,Object?>) onOpen;
 final Future<void> Function([Map<String,Object?>?]) onEdit;
 final Future<void> Function() onChanged;
 final Future<void> Function() onSettings;
 final Future<void> Function() onAdd;
 const MZKanbanBoard({super.key,required this.orders,required this.onOpen,required this.onEdit,required this.onChanged,required this.onSettings,required this.onAdd});
 @override State<MZKanbanBoard> createState()=>_MZKanbanBoardState();
}
class _MZKanbanBoardState extends State<MZKanbanBoard>{
 static const stages=[('created','Создан',Color(0xff8292a5)),('unprocessed','Не обработан',Color(0xffffa43a)),('work','В работе',Color(0xff329cf5)),('done','Выполнен',Color(0xff31c48d)),('cancelled','Отменён',Color(0xffe05a67))];
 bool moving=false;
 Future<void> move(Map<String,Object?> order,String status)async{
  if((order['status']??'work')==status||moving)return;
  setState(()=>moving=true);
  final db=await openMZDatabase();
  await db.update('orders',{'status':status},where:'id=?',whereArgs:[order['id']]);
  await widget.onChanged();
  if(mounted)setState(()=>moving=false);
 }
 Widget orderCard(Map<String,Object?> order){
  return Draggable<Map<String,Object?>>(
   data:order,
   feedback:Material(color:Colors.transparent,child:SizedBox(width:250,child:Card(elevation:8,child:Padding(padding:const EdgeInsets.all(14),child:Text('№${order['number']??''} · ${order['customer']??'Без заказчика'}',maxLines:2))))),
   childWhenDragging:Opacity(opacity:.25,child:_card(order)),
   child:_card(order),
  );
 }
 Widget _card(Map<String,Object?> order){
  return Card(child:InkWell(borderRadius:BorderRadius.circular(12),onTap:()=>widget.onOpen(order),child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
   Row(children:[Expanded(child:Text('№${order['number']??'—'}',style:const TextStyle(fontWeight:FontWeight.bold))),Icon(Icons.open_in_new,size:15,color:Theme.of(context).colorScheme.primary)]),
   const SizedBox(height:6),Text((order['customer']??'Без заказчика').toString(),maxLines:2,overflow:TextOverflow.ellipsis),
   if((order['address']??'').toString().isNotEmpty)Padding(padding:const EdgeInsets.only(top:4),child:Text(order['address'].toString(),maxLines:1,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.bodySmall)),
   const SizedBox(height:8),Row(children:[Expanded(child:Text((order['accepted']??'').toString(),style:Theme.of(context).textTheme.labelSmall)),IconButton(visualDensity:VisualDensity.compact,tooltip:'Изменить заказ',onPressed:()=>widget.onEdit(order),icon:const Icon(Icons.edit_outlined,size:17))]),
  ]))));
 }
 @override Widget build(BuildContext context){
  final total=widget.orders.where((o)=>(o['status']??'work')!='cancelled').length;
  final done=widget.orders.where((o)=>o['status']=='done').length;
  return Scaffold(appBar:AppBar(title:const Text('Канбан · Воронка продаж'),actions:[IconButton(tooltip:'Настроить карточку заказа',onPressed:widget.onSettings,icon:const Icon(Icons.tune)),IconButton(tooltip:'Новый заказ',onPressed:widget.onAdd,icon:const Icon(Icons.add))]),
   body:Column(children:[
    Padding(padding:const EdgeInsets.fromLTRB(12,10,12,4),child:Row(children:[Expanded(child:Text('Всего в воронке: $total',style:const TextStyle(fontWeight:FontWeight.w600))),Text('Выполнено: $done',style:TextStyle(color:const Color(0xff31c48d),fontWeight:FontWeight.bold))])),
    Expanded(child:LayoutBuilder(builder:(context,constraints)=>ListView.builder(scrollDirection:Axis.horizontal,padding:const EdgeInsets.fromLTRB(8,8,8,16),itemCount:stages.length,itemBuilder:(context,index){
     final stage=stages[index];final key=stage.$1;final rows=widget.orders.where((o)=>(o['status']??'work')==key).toList();
     return DragTarget<Map<String,Object?>>(
      onWillAcceptWithDetails:(d)=>d.data['status']!=key,
      onAcceptWithDetails:(d)=>move(d.data,key),
      builder:(context,candidates,rejected)=>AnimatedContainer(duration:const Duration(milliseconds:160),width:276,margin:const EdgeInsets.symmetric(horizontal:5),padding:const EdgeInsets.all(9),decoration:BoxDecoration(color:stage.$3.withOpacity(candidates.isNotEmpty ? .13 : .055),borderRadius:BorderRadius.circular(16),border:Border.all(color:candidates.isNotEmpty ? stage.$3 : stage.$3.withOpacity(.22),width:candidates.isNotEmpty ? 2 : 1)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
       Row(children:[Expanded(child:Text(stage.$2,style:TextStyle(fontWeight:FontWeight.bold,color:stage.$3))),Container(padding:const EdgeInsets.symmetric(horizontal:9,vertical:4),decoration:BoxDecoration(color:stage.$3.withOpacity(.15),borderRadius:BorderRadius.circular(20)),child:Text('${rows.length}',style:TextStyle(color:stage.$3,fontWeight:FontWeight.bold)))]),
       const SizedBox(height:8),Expanded(child:rows.isEmpty?Center(child:Text('Перетащите заказ сюда',textAlign:TextAlign.center,style:Theme.of(context).textTheme.bodySmall)):ListView.builder(itemCount:rows.length,itemBuilder:(context,i)=>orderCard(rows[i]))),
      ])),
     );
    }))),
    if(moving)const LinearProgressIndicator(),
   ]));
 }
}
