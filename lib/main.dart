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
final moneyFormat = NumberFormat.currency(locale:'ru_RU',symbol:'₽',decimalDigits:0);
double val(Object? v)=>(v as num?)?.toDouble()??0;
double parse(String s)=>double.tryParse(s.replaceAll(' ','').replaceAll(',','.'))??0;

Future<Database> openMZDatabase() async {
 final dbPath=path.join(await getDatabasesPath(),'mz.db');
 return openDatabase(dbPath,version:11,
 onUpgrade:(db,oldVersion,newVersion)async{
  if(oldVersion<2)await db.execute("ALTER TABLE orders ADD COLUMN customer TEXT NOT NULL DEFAULT ''");
  if(oldVersion<3){await db.execute("ALTER TABLE orders ADD COLUMN measurement_price REAL NOT NULL DEFAULT 0");await db.execute("ALTER TABLE orders ADD COLUMN penalty REAL NOT NULL DEFAULT 0");}
  if(oldVersion<4)await db.execute("ALTER TABLE orders ADD COLUMN advances_paid REAL NOT NULL DEFAULT 0");
  if(oldVersion<5){await db.execute("ALTER TABLE orders ADD COLUMN calculation_type TEXT NOT NULL DEFAULT 'area'");await db.execute("ALTER TABLE orders ADD COLUMN fixed_amount REAL NOT NULL DEFAULT 0");await db.execute("ALTER TABLE orders ADD COLUMN contract_amount REAL NOT NULL DEFAULT 0");await db.execute("ALTER TABLE orders ADD COLUMN percent_rate REAL NOT NULL DEFAULT 0");}
  if(oldVersion<6)await db.execute('CREATE TABLE IF NOT EXISTS financial_transactions(id INTEGER PRIMARY KEY AUTOINCREMENT,order_id INTEGER,type TEXT NOT NULL,date TEXT NOT NULL,amount REAL NOT NULL,note TEXT)');
  if(oldVersion<7){await db.execute("ALTER TABLE orders ADD COLUMN status TEXT NOT NULL DEFAULT 'work'");await db.execute('CREATE TABLE IF NOT EXISTS order_files(id INTEGER PRIMARY KEY AUTOINCREMENT,order_id INTEGER NOT NULL,name TEXT NOT NULL,mime TEXT,size INTEGER NOT NULL,data BLOB NOT NULL,added_at TEXT NOT NULL)');await db.execute('CREATE TABLE IF NOT EXISTS order_messages(id INTEGER PRIMARY KEY AUTOINCREMENT,order_id INTEGER NOT NULL,text TEXT NOT NULL,created_at TEXT NOT NULL)');}
   if(oldVersion<8){await db.execute('ALTER TABLE orders ADD COLUMN cover BLOB');await db.execute("ALTER TABLE orders ADD COLUMN cover_name TEXT NOT NULL DEFAULT ''");}
  if(oldVersion<9){await db.execute("CREATE TABLE clients(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT NOT NULL,phone TEXT NOT NULL DEFAULT '',address TEXT NOT NULL DEFAULT '',note TEXT NOT NULL DEFAULT '')");await db.execute("INSERT INTO clients(name) SELECT DISTINCT TRIM(customer) FROM orders WHERE TRIM(customer)<>''");}
  if(oldVersion<10){await db.execute('ALTER TABLE orders ADD COLUMN client_id INTEGER');await db.execute("UPDATE orders SET client_id=(SELECT id FROM clients WHERE clients.name=orders.customer COLLATE NOCASE LIMIT 1) WHERE TRIM(customer)<>''");}
  if(oldVersion<11){await db.execute("ALTER TABLE orders ADD COLUMN custom_data TEXT NOT NULL DEFAULT '{}'");await db.execute('CREATE TABLE order_template_fields(id INTEGER PRIMARY KEY AUTOINCREMENT,label TEXT NOT NULL,type TEXT NOT NULL DEFAULT \'text\',visible INTEGER NOT NULL DEFAULT 1,sort_order INTEGER NOT NULL DEFAULT 0)');}
 },
 onCreate:(db,v)async{
  await db.execute("CREATE TABLE orders(id INTEGER PRIMARY KEY AUTOINCREMENT,number TEXT,customer TEXT NOT NULL DEFAULT '',address TEXT,accepted TEXT,completed TEXT,area REAL,rate REAL,measurement_price REAL NOT NULL DEFAULT 0,penalty REAL NOT NULL DEFAULT 0,advances_paid REAL NOT NULL DEFAULT 0,note TEXT,calculation_type TEXT NOT NULL DEFAULT 'area',fixed_amount REAL NOT NULL DEFAULT 0,contract_amount REAL NOT NULL DEFAULT 0,percent_rate REAL NOT NULL DEFAULT 0,status TEXT NOT NULL DEFAULT 'work',cover BLOB,cover_name TEXT NOT NULL DEFAULT '',client_id INTEGER,custom_data TEXT NOT NULL DEFAULT '{}')");
  await db.execute('CREATE TABLE advances(id INTEGER PRIMARY KEY AUTOINCREMENT,date TEXT,amount REAL,note TEXT)');
  await db.execute('CREATE TABLE financial_transactions(id INTEGER PRIMARY KEY AUTOINCREMENT,order_id INTEGER,type TEXT NOT NULL,date TEXT NOT NULL,amount REAL NOT NULL,note TEXT)');
  await db.execute('CREATE TABLE order_files(id INTEGER PRIMARY KEY AUTOINCREMENT,order_id INTEGER NOT NULL,name TEXT NOT NULL,mime TEXT,size INTEGER NOT NULL,data BLOB NOT NULL,added_at TEXT NOT NULL)');
  await db.execute('CREATE TABLE order_messages(id INTEGER PRIMARY KEY AUTOINCREMENT,order_id INTEGER NOT NULL,text TEXT NOT NULL,created_at TEXT NOT NULL)');
  await db.execute("CREATE TABLE clients(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT NOT NULL,phone TEXT NOT NULL DEFAULT '',address TEXT NOT NULL DEFAULT '',note TEXT NOT NULL DEFAULT '')");
  await db.execute("CREATE TABLE order_template_fields(id INTEGER PRIMARY KEY AUTOINCREMENT,label TEXT NOT NULL,type TEXT NOT NULL DEFAULT 'text',visible INTEGER NOT NULL DEFAULT 1,sort_order INTEGER NOT NULL DEFAULT 0)");
 });
}
double accrued(Map<String,Object?> r){
 final t=(r['calculation_type']??'area').toString();
 final work=t=='fixed'?val(r['fixed_amount']):t=='percent'?val(r['contract_amount'])*val(r['percent_rate'])/100:val(r['area'])*val(r['rate']);
 return work+val(r['measurement_price'])-val(r['penalty']);
}
double debt(Map<String,Object?> r)=>(accrued(r)-val(r['advances_paid'])).clamp(0,double.infinity);

void main()=>runApp(const MZApp());
class MZApp extends StatefulWidget{const MZApp({super.key});@override State<MZApp> createState()=>_MZAppState();}
class _MZAppState extends State<MZApp>{
 bool dark=true;int accent=0xff168df5;double scale=.6;
 @override void initState(){super.initState();load();}
 Future<void> load()async{final p=await SharedPreferences.getInstance();if(!(p.getBool('uiScaleV2')??false)){await p.setDouble('uiScale',.6);await p.setBool('uiScaleV2',true);}if(mounted)setState((){dark=p.getBool('dark')??true;accent=p.getInt('accent')??0xff168df5;scale=p.getDouble('uiScale')??.6;});}
 Future<void> settings(bool d,int c,double s)async{final p=await SharedPreferences.getInstance();await p.setBool('dark',d);await p.setInt('accent',c);await p.setDouble('uiScale',s);if(mounted)setState((){dark=d;accent=c;scale=s;});}
 @override Widget build(BuildContext context)=>MaterialApp(title:'MZ',debugShowCheckedModeBanner:false,themeMode:dark?ThemeMode.dark:ThemeMode.light,
 theme:ThemeData(useMaterial3:true,colorScheme:ColorScheme.fromSeed(seedColor:Color(accent))),
 darkTheme:ThemeData(useMaterial3:true,colorScheme:ColorScheme.fromSeed(seedColor:Color(accent),brightness:Brightness.dark),scaffoldBackgroundColor:const Color(0xff0c111b),cardColor:const Color(0xff182232)),
 builder:(c,child){final m=MediaQuery.of(c);final s=scale.clamp(.6,1.4).toDouble();final size=Size(m.size.width/s,m.size.height/s);return Transform.scale(scale:s,alignment:Alignment.topLeft,child:SizedBox(width:size.width,height:size.height,child:MediaQuery(data:m.copyWith(size:size,textScaler:TextScaler.noScaling,padding:EdgeInsets.fromLTRB(m.padding.left/s,m.padding.top/s,m.padding.right/s,m.padding.bottom/s)),child:child??const SizedBox())));},
 home:MZHome(dark:dark,accent:accent,scale:scale,onSettings:settings));
}
class MZHome extends StatefulWidget{
 final bool dark;final int accent;final double scale;final Future<void> Function(bool,int,double) onSettings;
 const MZHome({super.key,required this.dark,required this.accent,required this.scale,required this.onSettings});
 @override State<MZHome> createState()=>_MZHomeState();
}
class _MZHomeState extends State<MZHome>{
 int tab=0;int orderFilter=0;List<Map<String,Object?>> orders=[],transactions=[],clients=[],allFiles=[],allMessages=[];
 @override void initState(){super.initState();refresh();}
 Future<void> refresh()async{final db=await openMZDatabase();final o=await db.query('orders',orderBy:'id DESC');final t=await db.query('financial_transactions',orderBy:'id DESC');final cl=await db.query('clients',orderBy:'name COLLATE NOCASE');final fs=await db.query('order_files',orderBy:'id DESC');final ms=await db.query('order_messages',orderBy:'id DESC');if(mounted)setState((){orders=o;transactions=t;clients=cl;allFiles=fs;allMessages=ms;});}
 Future<void> editClient([Map<String,Object?>? row])async{final name=TextEditingController(text:'${row?['name']??''}'),phone=TextEditingController(text:'${row?['phone']??''}'),address=TextEditingController(text:'${row?['address']??''}'),note=TextEditingController(text:'${row?['note']??''}');final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text(row==null?'Новый клиент':'Изменить клиента'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:name,decoration:const InputDecoration(labelText:'Имя / название')),TextField(controller:phone,keyboardType:TextInputType.phone,decoration:const InputDecoration(labelText:'Телефон')),TextField(controller:address,decoration:const InputDecoration(labelText:'Адрес')),TextField(controller:note,decoration:const InputDecoration(labelText:'Комментарий'))])),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Сохранить'))]));if(ok==true&&name.text.trim().isNotEmpty){final db=await openMZDatabase();final data={'name':name.text.trim(),'phone':phone.text.trim(),'address':address.text.trim(),'note':note.text.trim()};if(row==null){await db.insert('clients',data);}else{final oldName=(row['name']??'').toString();await db.update('clients',data,where:'id=?',whereArgs:[row['id']]);if(oldName!=name.text.trim())await db.update('orders',{'customer':name.text.trim()},where:'customer=?',whereArgs:[oldName]);}await refresh();}name.dispose();phone.dispose();address.dispose();note.dispose();}
 Future<void> editOrder([Map<String,Object?>? row])async{final ok=await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>OrderForm(order:row)));if(ok==true)refresh();}
 Future<void> openOrderDetails(Map<String,Object?> row)async{await Navigator.push(context,MaterialPageRoute(builder:(_)=>OrderDetails(order:row)));refresh();}
 void msg(String s)=>ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));
 Future<void> globalSearch()async{final q=TextEditingController();await showSearch(context:context,delegate:MZSearchDelegate(orders:orders,clients:clients,transactions:transactions,files:allFiles,messages:allMessages,onOrder:openOrderDetails,onClient:editClient));q.dispose();}
 Future<void> addOperation()async{
  if(orders.isEmpty){msg('Сначала добавьте заказ');return;}
  int? selected=orders.first['id'] as int?;String type='payment';final amount=TextEditingController(),note=TextEditingController();
  final ok=await showDialog<bool>(context:context,builder:(c)=>StatefulBuilder(builder:(c,setD)=>AlertDialog(title:const Text('Новая операция'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
   SegmentedButton<String>(segments:const[ButtonSegment(value:'payment',label:Text('Поступление')),ButtonSegment(value:'expense',label:Text('Выплата'))],selected:{type},onSelectionChanged:(v)=>setD(()=>type=v.first)),
   if(type=='payment')DropdownButtonFormField<int>(value:selected,decoration:const InputDecoration(labelText:'Заказ'),items:orders.map((r)=>DropdownMenuItem(value:r['id'] as int,child:Text('№${r['number']} · ${r['customer']}'))).toList(),onChanged:(v)=>setD(()=>selected=v)),
   TextField(controller:amount,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Сумма, ₽')),
   TextField(controller:note,decoration:const InputDecoration(labelText:'Комментарий')),
  ])),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Сохранить'))])));
  final n=parse(amount.text);
  if(ok==true&&n>0){final db=await openMZDatabase();if(type=='payment'&&selected!=null){final r=orders.firstWhere((e)=>e['id']==selected);await db.update('orders',{'advances_paid':val(r['advances_paid'])+n},where:'id=?',whereArgs:[selected]);}
   await db.insert('financial_transactions',{'order_id':type=='payment'?selected:null,'type':type,'date':dateFormat.format(DateTime.now()),'amount':n,'note':note.text.trim()});await refresh();}
  amount.dispose();note.dispose();
 }
 Widget cardMetric(String title,double amount,IconData icon,{Color color=const Color(0xff168df5)})=>Card(child:ListTile(leading:CircleAvatar(backgroundColor:color.withOpacity(.16),child:Icon(icon,color:color)),title:Text(title),subtitle:Text(moneyFormat.format(amount),style:Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.bold))));
 Widget ordersPage(){
   final working=orders.where((r)=>(r['status']??'work')=='work').length;
   final completed=orders.where((r)=>r['status']=='done').length;
   final visible=orders.where((r)=>orderFilter==0?(r['status']??'work')=='work':r['status']=='done').toList();
   Widget statusCard(String title,int count,IconData icon,Color color,int filter){
    final selected=orderFilter==filter;
    return Expanded(child:InkWell(
     borderRadius:BorderRadius.circular(20),
     onTap:()=>setState(()=>orderFilter=filter),
     child:Container(
      padding:const EdgeInsets.all(16),
      decoration:BoxDecoration(color:color.withOpacity(selected ? .22 : .11),borderRadius:BorderRadius.circular(20),border:Border.all(color:selected?color:color.withOpacity(.18),width:selected?1.5:1)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
       Icon(icon,color:color,size:28),const SizedBox(height:12),
       Text(title,style:const TextStyle(fontWeight:FontWeight.w600)),
       Text('$count',style:Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight:FontWeight.bold,color:color)),
       Text('заказов',style:Theme.of(context).textTheme.bodySmall),
      ]),
     ),
    ));
   }
   return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Padding(padding:const EdgeInsets.fromLTRB(16,12,16,8),child:Row(children:[
     Expanded(child:Text('Заказы',style:Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight:FontWeight.bold))),
     IconButton(onPressed:()=>setState(()=>orderFilter=orderFilter==0?1:0),icon:const Icon(Icons.filter_list)),
    ])),
    Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Row(children:[
     statusCard('В работе',working,Icons.work_outline,const Color(0xff329cf5),0),
     const SizedBox(width:12),statusCard('Выполнено',completed,Icons.check_circle_outline,const Color(0xff31c48d),1),
    ])),
    Padding(padding:const EdgeInsets.fromLTRB(12,14,12,8),child:SizedBox(width:double.infinity,height:48,child:FilledButton.icon(onPressed:()=>editOrder(),icon:const Icon(Icons.add),label:const Text('Новый заказ')))),
    Padding(padding:const EdgeInsets.fromLTRB(16,8,16,4),child:Text(orderFilter==0?'Заказы в работе':'Выполненные заказы',style:const TextStyle(fontSize:17,fontWeight:FontWeight.bold))),
    Expanded(child:visible.isEmpty
     ? Center(child:Text(orderFilter==0?'Нет заказов в работе':'Нет выполненных заказов'))
     : ListView.builder(
      padding:const EdgeInsets.fromLTRB(12,0,12,12),itemCount:visible.length,
      itemBuilder:(context,index){
       final r=visible[index];final done=r['status']=='done';final color=done?const Color(0xff31c48d):const Color(0xff329cf5);
       return Card(child:ListTile(
        contentPadding:const EdgeInsets.symmetric(horizontal:12,vertical:6),
        leading:Container(width:54,height:54,decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(12),image:r['cover']==null?null:DecorationImage(image:MemoryImage(r['cover'] as Uint8List),fit:BoxFit.cover)),child:r['cover']==null?Icon(Icons.home_work_outlined,color:Theme.of(context).colorScheme.primary):null),
        title:Text('№${r['number']??''}'),subtitle:Text('${r['customer']??'Без заказчика'}\\n${r['accepted']??''}'),isThreeLine:true,
        trailing:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.end,children:[
         Container(padding:const EdgeInsets.symmetric(horizontal:9,vertical:5),decoration:BoxDecoration(color:color.withOpacity(.18),borderRadius:BorderRadius.circular(20)),child:Text(done?'Выполнен':'В работе',style:TextStyle(color:color,fontSize:11,fontWeight:FontWeight.w600))),
         const SizedBox(height:6),const Icon(Icons.chevron_right,size:18),
        ]),
        onTap:()=>openOrderDetails(r),
       ));
      },
     ),
    ),
   ]);
  }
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
  final byClient=<String,List<Map<String,Object?>>>{};for(final r in orders){final name=(r['customer']??'Без заказчика').toString();byClient.putIfAbsent(name,()=>[]).add(r);}
  Widget metric(String title,double value,IconData icon,Color color)=>Card(child:ListTile(leading:CircleAvatar(backgroundColor:color.withOpacity(.14),child:Icon(icon,color:color)),title:Text(title),trailing:Text(moneyFormat.format(value),style:const TextStyle(fontWeight:FontWeight.bold))));
  return ListView(padding:const EdgeInsets.all(14),children:[
   Text('Отчёты',style:Theme.of(context).textTheme.headlineMedium),
   const SizedBox(height:8),
   Text('Общая сводка',style:Theme.of(context).textTheme.titleLarge),
   Wrap(spacing:8,runSpacing:8,children:[
    SizedBox(width:MediaQuery.of(context).size.width*.42,child:Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('Всего заказов'),Text('${orders.length}',style:Theme.of(context).textTheme.headlineMedium)])))),
    SizedBox(width:MediaQuery.of(context).size.width*.42,child:Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('За текущий месяц'),Text('${monthOrders.length}',style:Theme.of(context).textTheme.headlineMedium)])))),
   ]),
   metric('Начислено по заказам',accruedTotal,Icons.calculate_outlined,Colors.blue),
   metric('Получено от заказчиков',paidTotal,Icons.south_west,Colors.green),
   metric('Остаток задолженности',debtTotal,Icons.hourglass_bottom,Colors.orange),
   metric('Фактические поступления',incoming,Icons.account_balance,Colors.teal),
   metric('Выплачено',outgoing,Icons.north_east,Colors.deepOrange),
   metric('Чистый денежный поток',incoming-outgoing,Icons.swap_vert,Colors.cyan),
   const SizedBox(height:12),Text('По месяцам',style:Theme.of(context).textTheme.titleLarge),
   if(monthly.isEmpty)const ListTile(title:Text('Нет данных по месяцам')),
   ...((monthly.entries.toList()..sort((a,b)=>b.key.compareTo(a.key))).map((e){final p=e.key.split('-');final title='${p[1]}.${p[0]}';return Card(child:ExpansionTile(title:Text(title),subtitle:Text('${e.value['orders']!.round()} заказов · начислено ${moneyFormat.format(e.value['accrued'])}'),children:[ListTile(title:const Text('Получено'),trailing:Text(moneyFormat.format(e.value['paid']))),ListTile(title:const Text('Долг'),trailing:Text(moneyFormat.format(e.value['debt'])))]));})),
   const SizedBox(height:12),Text('По заказчикам',style:Theme.of(context).textTheme.titleLarge),
   ...byClient.entries.map((e){final total=e.value.fold<double>(0,(s,r)=>s+accrued(r));final received=e.value.fold<double>(0,(s,r)=>s+val(r['advances_paid']));final debtSum=e.value.fold<double>(0,(s,r)=>s+debt(r));return Card(child:ExpansionTile(title:Text(e.key),subtitle:Text('${e.value.length} заказов · ${moneyFormat.format(total)} начислено'),children:[ListTile(title:const Text('Получено'),trailing:Text(moneyFormat.format(received))),ListTile(title:const Text('Долг'),trailing:Text(moneyFormat.format(debtSum))),...e.value.map((r)=>ListTile(title:Text('Заказ №${r['number']}'),subtitle:Text('${r['accepted']??''} · ${r['status']=='done'?'Выполнен':'В работе'}'),trailing:Text(moneyFormat.format(accrued(r))),onTap:()=>openOrderDetails(r)))]));}),
  ]);
 }
 Widget financePage(){
  final debtors=orders.where((r)=>debt(r)>0).toList();final incoming=transactions.where((r)=>r['type']=='payment').fold<double>(0,(s,r)=>s+val(r['amount']));final outgoing=transactions.where((r)=>r['type']=='expense').fold<double>(0,(s,r)=>s+val(r['amount']));
  return DefaultTabController(length:3,child:Column(children:[const TabBar(tabs:[Tab(text:'Баланс'),Tab(text:'Долги'),Tab(text:'История')]),Expanded(child:TabBarView(children:[
   ListView(padding:const EdgeInsets.all(14),children:[Card(child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('Общий баланс'),Text(moneyFormat.format(incoming-outgoing),style:Theme.of(context).textTheme.headlineLarge?.copyWith(fontWeight:FontWeight.bold))]))),cardMetric('Поступления',incoming,Icons.south_west,color:Colors.green),cardMetric('Выплаты',outgoing,Icons.north_east,color:Colors.orange),Card(child:ListTile(title:const Text('Задолженность заказчиков'),trailing:Text(moneyFormat.format(debtors.fold<double>(0,(s,r)=>s+debt(r))))))]),
   ListView(padding:const EdgeInsets.all(12),children:debtors.isEmpty?[const Center(child:Padding(padding:EdgeInsets.all(30),child:Text('Задолженностей нет')))]:debtors.map((r)=>Card(child:ListTile(title:Text('${r['customer']} · №${r['number']}'),subtitle:Text('Долг: ${moneyFormat.format(debt(r))}'),trailing:const Icon(Icons.chevron_right),onTap:()=>editOrder(r)))).toList()),
   ListView(padding:const EdgeInsets.all(12),children:transactions.isEmpty?[const Center(child:Padding(padding:EdgeInsets.all(30),child:Text('Операций пока нет')))]:transactions.map((r){final inc=r['type']=='payment';final related=orders.where((o)=>o['id']==r['order_id']).toList();return Card(child:ListTile(leading:Icon(inc?Icons.add_circle:Icons.remove_circle,color:inc?Colors.green:Colors.orange),title:Text('${inc?'Оплата':'Выплата'}${related.isEmpty?'':' · №${related.first['number']}'}'),subtitle:Text('${r['date']} · ${r['note']??''}'),trailing:Text('${inc?'+':'−'}${moneyFormat.format(val(r['amount']))}',style:TextStyle(color:inc?Colors.green:Colors.orange))));}).toList())
  ]))]));
 }
 Widget clientsPage(){return ListView(padding:const EdgeInsets.all(14),children:[Row(children:[Expanded(child:Text('Клиенты',style:Theme.of(context).textTheme.headlineMedium)),FilledButton.icon(onPressed:()=>editClient(),icon:const Icon(Icons.person_add_alt_1),label:const Text('Добавить'))]),const SizedBox(height:8),if(clients.isEmpty)const ListTile(title:Text('Клиентов пока нет')), ...clients.map((e){final count=orders.where((r)=>(r['customer']??'').toString().toLowerCase()==(e['name']??'').toString().toLowerCase()).length;return Card(child:ListTile(leading:const CircleAvatar(child:Icon(Icons.person_outline)),title:Text(e['name'] as String),subtitle:Text('${e['phone']??''} · $count заказ(ов)'),onTap:()=>editClient(e),trailing:const Icon(Icons.edit_outlined)));})]);}
  Widget profilePage(){
    const colors=[0xff168df5,0xff19c6b5,0xff287f79,0xff8a62b5,0xffd07835,0xffbd5364,0xff4c8b58,0xffe0a52b,0xff64748b,0xffe56b6f,0xff8b9cf6,0xfff08a4b];
  return ListView(padding:const EdgeInsets.all(14),children:[Text('Профиль',style:Theme.of(context).textTheme.headlineMedium),const Card(child:ListTile(leading:CircleAvatar(child:Icon(Icons.person)),title:Text('Профиль MZ'),subtitle:Text('Настройки приложения'))),
   Card(child:SwitchListTile(title:const Text('Тёмная тема'),value:widget.dark,onChanged:(v)=>widget.onSettings(v,widget.accent,widget.scale))),
   Card(child:Column(children:[ListTile(title:Text('Масштаб интерфейса · ${(widget.scale*100).round()}%')),Slider(min:.6,max:1.4,divisions:16,value:widget.scale,onChanged:(v)=>widget.onSettings(widget.dark,widget.accent,v)),const ListTile(title:Text('Цвет оформления, кнопок и навигации')),Padding(padding:const EdgeInsets.fromLTRB(16,0,16,16),child:Wrap(spacing:12,children:colors.map((c)=>InkWell(onTap:()=>widget.onSettings(widget.dark,c,widget.scale),child:CircleAvatar(backgroundColor:Color(c),radius:15,child:widget.accent==c?const Icon(Icons.check,color:Colors.white,size:16):null))).toList()))])),
   Card(child:ListTile(leading:const Icon(Icons.tune),title:const Text('Настройки шаблона заказа'),subtitle:const Text('Свои поля, типы и порядок отображения'),trailing:const Icon(Icons.chevron_right),onTap:()async{await Navigator.push(context,MaterialPageRoute(builder:(_)=>const OrderTemplateSettings()));})),
  ]);
 }
 Widget _navItem(int index,IconData icon,String label){
  final selected=tab==index;
  final accent=Color(widget.accent);
  return Expanded(child:InkWell(
   borderRadius:BorderRadius.circular(28),
   onTap:()=>setState(()=>tab=index),
   child:AnimatedContainer(
    duration:const Duration(milliseconds:220),
    curve:Curves.easeOutCubic,
    margin:const EdgeInsets.symmetric(horizontal:2,vertical:1),
    padding:const EdgeInsets.symmetric(vertical:1,horizontal:1),
    decoration:BoxDecoration(color:selected?accent.withOpacity(.18):Colors.transparent,borderRadius:BorderRadius.circular(24)),
    child:Column(mainAxisSize:MainAxisSize.min,children:[
     Icon(icon,color:selected?accent:Theme.of(context).colorScheme.onSurface.withOpacity(.68),size:15),
     const SizedBox(height:2),
     Text(label,maxLines:1,overflow:TextOverflow.clip,style:TextStyle(fontSize:7.5,fontWeight:selected?FontWeight.w700:FontWeight.w500,color:selected?accent:Theme.of(context).colorScheme.onSurface.withOpacity(.68))),
     const SizedBox(height:2),
     Container(width:4,height:4,decoration:BoxDecoration(color:selected?accent:Colors.transparent,shape:BoxShape.circle)),
    ]),
   ),
  ));
 }
 @override Widget build(BuildContext context){
  final pages=[ordersPage(),reportsPage(),financePage(),clientsPage(),profilePage()];
  final accent=Color(widget.accent);
  final scheme=Theme.of(context).colorScheme;
  return Scaffold(
   appBar:AppBar(title:Text(const ['Заказы','Отчёты','Финансы','Клиенты','Профиль'][tab]),actions:[IconButton(tooltip:'Поиск по приложению',onPressed:globalSearch,icon:const Icon(Icons.search)),if(tab==2)IconButton(tooltip:'Добавить финансовую операцию',onPressed:addOperation,icon:const Icon(Icons.add_circle_outline))]),
   body:pages[tab],
   bottomNavigationBar:SafeArea(top:false,child:Padding(
    padding:const EdgeInsets.fromLTRB(12,6,12,8),
    child:Row(children:[
     Expanded(child:Container(
      height:46,
      padding:const EdgeInsets.symmetric(horizontal:5,vertical:3),
      decoration:BoxDecoration(color:scheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(40),border:Border.all(color:scheme.outlineVariant.withOpacity(.55)),boxShadow:[BoxShadow(color:Colors.black.withOpacity(.18),blurRadius:18,offset:const Offset(0,7))]),
      child:Row(children:[
       _navItem(0,Icons.receipt_long_outlined,'Заказы'),
       _navItem(1,Icons.assessment_outlined,'Отчёты'),
       _navItem(2,Icons.account_balance_wallet_outlined,'Финансы'),
       _navItem(3,Icons.people_alt_outlined,'Клиенты'),
        _navItem(4,Icons.person_outline,'Профиль'),
      ]),
     )),
     const SizedBox(width:6),
     Material(color:accent,shape:const CircleBorder(),elevation:5,child:InkWell(
      customBorder:const CircleBorder(),
      onTap:()=>editOrder(),
      child:SizedBox(width:40,height:40,child:Icon(Icons.add,color:scheme.onPrimary,size:22)),
     )),
    ]),
   )),
  );
 }
}

class OrderTemplateSettings extends StatefulWidget {
 const OrderTemplateSettings({super.key});
 @override
 State<OrderTemplateSettings> createState()=>_OrderTemplateSettingsState();
}
class _OrderTemplateSettingsState extends State<OrderTemplateSettings> {
 List<Map<String,Object?>> fields=[];
 @override void initState(){super.initState();load();}
 Future<void> load()async{
  final db=await openMZDatabase();
  final rows=await db.query('order_template_fields',orderBy:'sort_order,id');
  if(mounted)setState(()=>fields=rows);
 }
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
  final db=await openMZDatabase();
  await db.delete('order_template_fields',where:'id=?',whereArgs:[row['id']]);
  await load();
 }
 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(title:const Text('Шаблон заказа')),
  body:ListView(
   padding:const EdgeInsets.all(14),
   children:[
    const Text('Дополнительные поля',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold)),
    const Padding(
     padding:EdgeInsets.symmetric(vertical:8),
     child:Text('Создавайте собственные поля для заказов. Они сохраняются отдельно в каждой карточке. Можно менять название, тип, видимость и порядок.'),
    ),
    ...fields.asMap().entries.map((entry){
     final index=entry.key;final row=entry.value;
     final visible=(row['visible'] as int? ?? 1)==1;
     final type=(row['type']??'text').toString();
     return Card(child:ListTile(
      leading:const Icon(Icons.drag_handle),
      title:Text((row['label']??'').toString()),
      subtitle:Text(type=='number'?'Число':type=='date'?'Дата':'Текст'),
      trailing:Wrap(
       spacing:0,
       children:[
        IconButton(tooltip:'Выше',onPressed:index==0?null:()=>move(index,-1),icon:const Icon(Icons.arrow_upward,size:18)),
        IconButton(tooltip:'Ниже',onPressed:index==fields.length-1?null:()=>move(index,1),icon:const Icon(Icons.arrow_downward,size:18)),
        Switch(value:visible,onChanged:(value)=>toggle(row,value)),
        IconButton(tooltip:'Изменить',onPressed:()=>edit(row),icon:const Icon(Icons.edit_outlined)),
        IconButton(tooltip:'Удалить',onPressed:()=>remove(row),icon:const Icon(Icons.delete_outline)),
       ],
      ),
     ));
    }),
    const SizedBox(height:12),
    FilledButton.icon(onPressed:()=>edit(),icon:const Icon(Icons.add),label:const Text('Добавить поле')),
   ],
  ),
 );
}

class OrderForm extends StatefulWidget{final Map<String,Object?>? order;const OrderForm({super.key,this.order});@override State<OrderForm> createState()=>_OrderFormState();}
class _OrderFormState extends State<OrderForm>{
 final number=TextEditingController(),customer=TextEditingController(),address=TextEditingController(),area=TextEditingController(),rate=TextEditingController(),fixed=TextEditingController(),contract=TextEditingController(),percent=TextEditingController(),measurement=TextEditingController(),penalty=TextEditingController(),paid=TextEditingController(),note=TextEditingController();
 Uint8List? cover;String coverName='';int? selectedClientId;
 List<Map<String,Object?>> templateFields=[];final Map<int,TextEditingController> customControllers={};
 String calc='area';String status='work';DateTime accepted=DateTime.now(),completed=DateTime.now();
 @override void initState(){super.initState();loadTemplateFields();final r=widget.order;if(r!=null){try{final raw=jsonDecode((r['custom_data']??'{}').toString()) as Map<String,dynamic>;for(final e in raw.entries){final id=int.tryParse(e.key);if(id!=null)customControllers[id]=TextEditingController(text:'${e.value??''}');}}catch(_){}selectedClientId=r['client_id'] as int?;cover=r['cover'] as Uint8List?;coverName=(r['cover_name']??'').toString();number.text='${r['number']??''}';customer.text='${r['customer']??''}';address.text='${r['address']??''}';area.text='${r['area']??''}';rate.text='${r['rate']??''}';fixed.text='${r['fixed_amount']??''}';contract.text='${r['contract_amount']??''}';percent.text='${r['percent_rate']??''}';calc=(r['calculation_type']??'area').toString();status=(r['status']??'work').toString();measurement.text='${r['measurement_price']??0}';penalty.text='${r['penalty']??0}';paid.text='${r['advances_paid']??0}';note.text='${r['note']??''}';accepted=dateFormat.parse((r['accepted']??dateFormat.format(DateTime.now())).toString());completed=dateFormat.parse((r['completed']??dateFormat.format(DateTime.now())).toString());}}
 Future<void> loadTemplateFields()async{final db=await openMZDatabase();final rows=await db.query('order_template_fields',where:'visible=1',orderBy:'sort_order,id');if(!mounted)return;setState((){templateFields=rows;for(final f in rows){final id=f['id'] as int;customControllers.putIfAbsent(id,()=>TextEditingController());}});}
 @override void dispose(){for(final c in [number,customer,address,area,rate,fixed,contract,percent,measurement,penalty,paid,note,...customControllers.values]){c.dispose();}super.dispose();}
 Future<void> pickCover()async{final p=await FilePicker.platform.pickFiles(type:FileType.image,withData:true);if(p!=null&&p.files.single.bytes!=null)setState((){cover=p.files.single.bytes;coverName=p.files.single.name;});}
 Future<void> pick(bool a)async{final d=await showDatePicker(context:context,initialDate:a?accepted:completed,firstDate:DateTime(2000),lastDate:DateTime(2100));if(d!=null)setState(()=>a?accepted=d:completed=d);}
 Widget field(TextEditingController c,String label)=>TextField(controller:c,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:label));
 double get work=>calc=='fixed'?parse(fixed.text):calc=='percent'?parse(contract.text)*parse(percent.text)/100:parse(area.text)*parse(rate.text);
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(widget.order==null?'Новый заказ':'Редактировать заказ')),body:ListView(padding:const EdgeInsets.all(16),children:[
  Card(child:ListTile(leading:cover==null?const CircleAvatar(child:Icon(Icons.image_outlined)):ClipRRect(borderRadius:BorderRadius.circular(8),child:Image.memory(cover!,width:52,height:52,fit:BoxFit.cover)),title:const Text('Обложка заказа'),subtitle:Text(coverName.isEmpty?'Добавить изображение':coverName),trailing:IconButton(onPressed:pickCover,icon:const Icon(Icons.photo_camera_back_outlined)),onTap:pickCover)),
  TextField(controller:number,decoration:const InputDecoration(labelText:'Номер заказа')),TextField(controller:customer,decoration:const InputDecoration(labelText:'Заказчик')),FutureBuilder<List<Map<String,Object?>>>(future:openMZDatabase().then((db)=>db.query('clients',orderBy:'name COLLATE NOCASE')),builder:(context,snapshot){final names=snapshot.data??[];if(names.isEmpty)return const SizedBox.shrink();final ids=names.map((r)=>r['id'] as int).toSet();final selected=ids.contains(selectedClientId)?selectedClientId:null;return DropdownButtonFormField<int>(value:selected,decoration:const InputDecoration(labelText:'Выбрать клиента из справочника'),items:names.map((r)=>DropdownMenuItem<int>(value:r['id'] as int,child:Text(r['name'] as String))).toList(),onChanged:(v){final client=names.firstWhere((r)=>r['id']==v);setState((){selectedClientId=v;customer.text=(client['name']??'').toString();final clientAddress=(client['address']??'').toString();if(clientAddress.isNotEmpty)address.text=clientAddress;});});}),TextField(controller:address,decoration:const InputDecoration(labelText:'Адрес объекта')),
  ListTile(title:const Text('Дата принятия'),subtitle:Text(dateFormat.format(accepted)),onTap:()=>pick(true)),ListTile(title:const Text('Дата выполнения'),subtitle:Text(dateFormat.format(completed)),onTap:()=>pick(false)),
  const SizedBox(height:8),const Text('Статус заказа'),SegmentedButton<String>(segments:const[ButtonSegment(value:'work',label:Text('В работе')),ButtonSegment(value:'done',label:Text('Выполнен'))],selected:{status},onSelectionChanged:(v)=>setState(()=>status=v.first)),const SizedBox(height:12),const Text('Способ расчёта'),SegmentedButton<String>(segments:const[ButtonSegment(value:'area',label:Text('По м²')),ButtonSegment(value:'fixed',label:Text('Фикс.')),ButtonSegment(value:'percent',label:Text('Процент'))],selected:{calc},onSelectionChanged:(v)=>setState(()=>calc=v.first)),
  if(calc=='area')... [field(area,'Площадь, м²'),field(rate,'Цена за м², ₽')],if(calc=='fixed')field(fixed,'Фиксированная оплата, ₽'),if(calc=='percent')... [field(contract,'Полная сумма заказа клиента, ₽'),field(percent,'Ваш процент, %')],
  Card(child:ListTile(title:const Text('Оплата за работу'),trailing:Text(moneyFormat.format(work)))),field(measurement,'Доход за замер, ₽'),field(penalty,'Штраф, ₽'),field(paid,'Получено авансами и оплатами, ₽'),field(note,'Комментарий'),
  if(templateFields.isNotEmpty)const Padding(padding:EdgeInsets.only(top:18,bottom:4),child:Text('Дополнительные поля',style:TextStyle(fontSize:16,fontWeight:FontWeight.bold))),
  ...templateFields.map((f){final id=f['id'] as int;final c=customControllers.putIfAbsent(id,()=>TextEditingController());final type=(f['type']??'text').toString();return Padding(padding:const EdgeInsets.only(top:8),child:TextField(controller:c,keyboardType:type=='number'?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,decoration:InputDecoration(labelText:f['label'] as String,prefixIcon:Icon(type=='number'?Icons.numbers_outlined:type=='date'?Icons.calendar_today_outlined:Icons.edit_outlined)),onTap:type=='date'?()async{final d=await showDatePicker(context:context,initialDate:DateTime.now(),firstDate:DateTime(2000),lastDate:DateTime(2100));if(d!=null)c.text=dateFormat.format(d);}:null,readOnly:type=='date'));}),
  const SizedBox(height:20),FilledButton(onPressed:()async{
   if(number.text.trim().isEmpty||(calc=='area'&&(parse(area.text)<=0||parse(rate.text)<0))||(calc=='fixed'&&parse(fixed.text)<0)||(calc=='percent'&&(parse(contract.text)<=0||parse(percent.text)<0||parse(percent.text)>100))||parse(paid.text)<0||parse(penalty.text)<0||parse(measurement.text)<0){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Проверьте номер заказа и суммы')));return;}
   final db=await openMZDatabase();final values=<String,Object?>{'number':number.text.trim(),'customer':customer.text.trim(),'client_id':selectedClientId,'address':address.text.trim(),'accepted':dateFormat.format(accepted),'completed':dateFormat.format(completed),'calculation_type':calc,'area':parse(area.text),'rate':parse(rate.text),'fixed_amount':parse(fixed.text),'contract_amount':parse(contract.text),'percent_rate':parse(percent.text),'status':status,'measurement_price':parse(measurement.text),'penalty':parse(penalty.text),'advances_paid':parse(paid.text),'note':note.text.trim(),'cover':cover,'cover_name':coverName,'custom_data':jsonEncode({for(final e in customControllers.entries)e.key.toString():e.value.text})};
   if(widget.order==null){await db.insert('orders',values);}else{await db.update('orders',values,where:'id=?',whereArgs:[widget.order!['id']]);}if(mounted)Navigator.pop(context,true);
  },child:Text(widget.order==null?'Сохранить заказ':'Сохранить изменения'))
 ]));
}

class OrderDetails extends StatefulWidget {
 final Map<String,Object?> order;
 const OrderDetails({super.key,required this.order});
 @override State<OrderDetails> createState()=>_OrderDetailsState();
}
class _OrderDetailsState extends State<OrderDetails> {
 Widget _detailLine(String label,String value,{bool highlight=false})=>Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Row(children:[Expanded(child:Text(label,style:TextStyle(fontWeight:highlight?FontWeight.bold:FontWeight.normal))),Text(value,style:TextStyle(fontWeight:FontWeight.bold,color:highlight?const Color(0xff19c6b5):null))]));

 List<Map<String,Object?>> files=[],messages=[];
 late Map<String,Object?> currentOrder;
 final message=TextEditingController();
 int get orderId=>widget.order['id'] as int;
 @override void initState(){super.initState();currentOrder=Map<String,Object?>.from(widget.order);load();}
 @override void dispose(){message.dispose();super.dispose();}
 Future<void> load()async{final db=await openMZDatabase();final latest=await db.query('orders',where:'id=?',whereArgs:[orderId],limit:1);final f=await db.query('order_files',where:'order_id=?',whereArgs:[orderId],orderBy:'id DESC');final m=await db.query('order_messages',where:'order_id=?',whereArgs:[orderId],orderBy:'id DESC');if(mounted)setState((){if(latest.isNotEmpty)currentOrder=latest.first;files=f;messages=m;});}
 Future<void> editAmount(String field,String title)async{final controller=TextEditingController(text:'${currentOrder[field]??0}');final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text(title),content:TextField(controller:controller,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(suffixText:'₽')),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Сохранить'))]));final n=parse(controller.text);controller.dispose();if(ok!=true||n<0)return;final old=val(currentOrder[field]);final db=await openMZDatabase();await db.update('orders',{field:n},where:'id=?',whereArgs:[orderId]);if(field=='advances_paid'&&n!=old){await db.insert('financial_transactions',{'order_id':orderId,'type':n>old?'payment':'expense','date':dateFormat.format(DateTime.now()),'amount':(n-old).abs(),'note':'Корректировка суммы в карточке заказа'});}await load();}
 Future<void> addPayment()async{final controller=TextEditingController();final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Добавить оплату'),content:TextField(controller:controller,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Сумма, ₽')),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Добавить'))]));final n=parse(controller.text);controller.dispose();if(ok!=true||n<=0)return;final db=await openMZDatabase();await db.update('orders',{'advances_paid':val(currentOrder['advances_paid'])+n},where:'id=?',whereArgs:[orderId]);await db.insert('financial_transactions',{'order_id':orderId,'type':'payment','date':dateFormat.format(DateTime.now()),'amount':n,'note':'Оплата из карточки заказа'});await load();}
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
 Future<void> sendMessage()async{final text=message.text.trim();if(text.isEmpty)return;final db=await openMZDatabase();await db.insert('order_messages',{'order_id':orderId,'text':text,'created_at':DateTime.now().toIso8601String()});message.clear();await load();}
 @override Widget build(BuildContext context)=>DefaultTabController(length:3,child:Scaffold(
  appBar:AppBar(title:Text('Заказ №${widget.order['number']}'),bottom:const TabBar(tabs:[Tab(text:'Заказ'),Tab(text:'Файлы'),Tab(text:'Сообщения')])),
  body:TabBarView(children:[
   ListView(padding:const EdgeInsets.all(16),children:[
    if(currentOrder['cover']!=null)ClipRRect(borderRadius:BorderRadius.circular(16),child:Image.memory(currentOrder['cover'] as Uint8List,height:170,width:double.infinity,fit:BoxFit.cover)),
    Card(child:ListTile(title:Text(currentOrder['status']=='done'?'Выполнен':'В работе'),subtitle:Text('Заказчик: ${currentOrder['customer']??'Не указан'}'),trailing:const Icon(Icons.person_outline))),
    Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     const Text('Расчёт и оплата',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),
     const SizedBox(height:12),
     Row(children:[Expanded(child:_detailLine('Начислено',moneyFormat.format(accrued(currentOrder)))),IconButton(tooltip:'Изменить сумму',onPressed:()=>editAmount(currentOrder['calculation_type']=='fixed'?'fixed_amount':currentOrder['calculation_type']=='percent'?'contract_amount':'rate',currentOrder['calculation_type']=='fixed'?'Фиксированная оплата':currentOrder['calculation_type']=='percent'?'Сумма договора':'Цена за м²'),icon:const Icon(Icons.edit_outlined,size:18))]),
     Row(children:[Expanded(child:_detailLine('Аванс',moneyFormat.format(val(currentOrder['advances_paid'])))),IconButton(tooltip:'Изменить аванс',onPressed:()=>editAmount('advances_paid','Авансы и оплаты'),icon:const Icon(Icons.edit_outlined,size:18))]),
     Row(children:[Expanded(child:_detailLine('Доход за замер',moneyFormat.format(val(currentOrder['measurement_price'])))),IconButton(onPressed:()=>editAmount('measurement_price','Доход за замер'),icon:const Icon(Icons.edit_outlined,size:18))]),
     Row(children:[Expanded(child:_detailLine('Штраф',moneyFormat.format(val(currentOrder['penalty'])))),IconButton(onPressed:()=>editAmount('penalty','Штраф'),icon:const Icon(Icons.edit_outlined,size:18))]),
     Align(alignment:Alignment.centerRight,child:TextButton.icon(onPressed:addPayment,icon:const Icon(Icons.add),label:const Text('Добавить оплату'))),
     const Divider(height:22),
     _detailLine('Остаток к выплате',moneyFormat.format(debt(currentOrder)),highlight:true),
    ]))),
    Card(child:Column(children:[
     ListTile(title:const Text('Информация о заказе'),subtitle:Text('${currentOrder['address']??'Адрес не указан'}\nПринят: ${currentOrder['accepted']??''} · Выполнение: ${currentOrder['completed']??''}'),isThreeLine:true),
     if((currentOrder['note']??'').toString().isNotEmpty)ListTile(title:const Text('Комментарий'),subtitle:Text('${currentOrder['note']}')),
    ])),
    Card(child:Column(children:[
     ListTile(title:const Text('Файлы и сообщения'),trailing:Text('${files.length+messages.length}',style:TextStyle(color:Theme.of(context).colorScheme.primary,fontWeight:FontWeight.bold))),
     if(files.isNotEmpty)SizedBox(height:94,child:ListView(scrollDirection:Axis.horizontal,padding:const EdgeInsets.symmetric(horizontal:12),children:files.take(5).map((f)=>Padding(padding:const EdgeInsets.only(right:8),child:InkWell(onTap:()=>previewAttachment(f),child:Container(width:82,decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(12)),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[_fileThumbnail(f,size:48),Padding(padding:const EdgeInsets.all(5),child:Text(f['name'] as String,maxLines:2,overflow:TextOverflow.ellipsis,textAlign:TextAlign.center,style:const TextStyle(fontSize:10)))]))))).toList())),
     Builder(builder:(tabContext)=>Padding(padding:const EdgeInsets.all(10),child:Row(children:[Expanded(child:OutlinedButton.icon(onPressed:()=>DefaultTabController.of(tabContext).animateTo(1),icon:const Icon(Icons.attach_file),label:const Text('Файлы'))),const SizedBox(width:8),Expanded(child:FilledButton.icon(onPressed:()=>DefaultTabController.of(tabContext).animateTo(2),icon:const Icon(Icons.chat_bubble_outline),label:const Text('Открыть чат')))])))
    ])),
    const SizedBox(height:8),FilledButton.icon(onPressed:()async{final ok=await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>OrderForm(order:currentOrder)));if(ok==true&&mounted)Navigator.pop(context,true);},icon:const Icon(Icons.edit),label:const Text('Изменить заказ')),
   ]),
   Column(children:[Padding(padding:const EdgeInsets.all(12),child:Row(children:[const Expanded(child:Text('Документы и изображения')),FilledButton.icon(onPressed:addFiles,icon:const Icon(Icons.attach_file),label:const Text('Добавить'))])),Expanded(child:files.isEmpty?const Center(child:Text('Файлов пока нет')):ListView(children:files.map((f)=>Card(child:ListTile(leading:_fileThumbnail(f,size:54),title:Text(f['name'] as String),subtitle:Text('${_sizeText(val(f['size']))} · ${DateFormat('dd.MM.yyyy HH:mm').format(DateTime.parse(f['added_at'] as String))}'),onTap:()=>previewAttachment(f),trailing:IconButton(icon:const Icon(Icons.delete_outline),onPressed:()=>removeFile(f['id'] as int))))).toList()))]),
   Column(children:[Expanded(child:messages.isEmpty?const Center(child:Text('Сообщений пока нет')):ListView(padding:const EdgeInsets.all(12),reverse:true,children:messages.map((m)=>Align(alignment:Alignment.centerLeft,child:Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(m['text'] as String),const SizedBox(height:4),Text(DateFormat('dd.MM.yyyy HH:mm').format(DateTime.parse(m['created_at'] as String)),style:Theme.of(context).textTheme.labelSmall)]))))).toList())),SafeArea(child:Padding(padding:const EdgeInsets.all(8),child:Row(children:[Expanded(child:TextField(controller:message,minLines:1,maxLines:4,decoration:const InputDecoration(hintText:'Написать сообщение',border:OutlineInputBorder()))),IconButton(onPressed:sendMessage,icon:const Icon(Icons.send))])))]),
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

class MZSearchDelegate extends SearchDelegate<void>{
 final List<Map<String,Object?>> orders,clients,transactions,files,messages;final Future<void> Function(Map<String,Object?>) onOrder;final Future<void> Function(Map<String,Object?>) onClient;
 MZSearchDelegate({required this.orders,required this.clients,required this.transactions,required this.files,required this.messages,required this.onOrder,required this.onClient});
 @override String get searchFieldLabel=>'Поиск по всем разделам';
 @override List<Widget>? buildActions(BuildContext context)=>[IconButton(onPressed:()=>query='',icon:const Icon(Icons.clear))];
 @override Widget? buildLeading(BuildContext context)=>IconButton(onPressed:()=>close(context,null),icon:const Icon(Icons.arrow_back));
 @override Widget buildResults(BuildContext context)=>_results();
 @override Widget buildSuggestions(BuildContext context)=>_results();
 Widget _results(){final q=query.trim().toLowerCase();if(q.isEmpty)return const Center(child:Text('Введите номер заказа, клиента, сумму или слово из комментария'));final matchingOrders=orders.where((r)=>['number','customer','address','note','accepted','completed','status','area','rate','fixed_amount','contract_amount','advances_paid'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))||moneyFormat.format(accrued(r)).toLowerCase().contains(q)||moneyFormat.format(debt(r)).toLowerCase().contains(q)).toList();final matchingClients=clients.where((r)=>['name','phone','address','note'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))).toList();final matchingTransactions=transactions.where((r)=>['type','date','amount','note'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))).toList();final matchingFiles=files.where((r)=>(r['name']??'').toString().toLowerCase().contains(q)).toList();final matchingMessages=messages.where((r)=>(r['text']??'').toString().toLowerCase().contains(q)).toList();return ListView(children:[if(matchingOrders.isNotEmpty)const ListTile(title:Text('Заказы')), ...matchingOrders.map((r)=>ListTile(leading:const Icon(Icons.receipt_long),title:Text('Заказ №${r['number']}'),subtitle:Text('${r['customer']} · ${r['accepted']??''}'),onTap:()=>onOrder(r))),if(matchingClients.isNotEmpty)const ListTile(title:Text('Клиенты')), ...matchingClients.map((r)=>ListTile(leading:const Icon(Icons.person_outline),title:Text(r['name'] as String),subtitle:Text(r['phone'] as String),onTap:()=>onClient(r))),if(matchingTransactions.isNotEmpty)const ListTile(title:Text('Финансы')), ...matchingTransactions.map((r)=>ListTile(leading:const Icon(Icons.account_balance_wallet_outlined),title:Text('${r['type']=='payment'?'Поступление':'Выплата'} · ${moneyFormat.format(val(r['amount']))}'),subtitle:Text('${r['date']} · ${r['note']??''}'))),if(matchingFiles.isNotEmpty)const ListTile(title:Text('Файлы')), ...matchingFiles.map((r)=>ListTile(leading:const Icon(Icons.attach_file),title:Text(r['name'] as String),subtitle:Text('Заказ №${r['order_id']}'),onTap:(){final match=orders.where((o)=>o['id']==r['order_id']).toList();if(match.isNotEmpty)onOrder(match.first);})) ,if(matchingMessages.isNotEmpty)const ListTile(title:Text('Сообщения')), ...matchingMessages.map((r)=>ListTile(leading:const Icon(Icons.chat_bubble_outline),title:Text((r['text'] as String).length>80?'${(r['text'] as String).substring(0,80)}…':r['text'] as String),subtitle:Text('Заказ №${r['order_id']}'),onTap:(){final match=orders.where((o)=>o['id']==r['order_id']).toList();if(match.isNotEmpty)onOrder(match.first);})) ,if(matchingOrders.isEmpty&&matchingClients.isEmpty&&matchingTransactions.isEmpty&&matchingFiles.isEmpty&&matchingMessages.isEmpty)const Center(child:Padding(padding:EdgeInsets.all(30),child:Text('Ничего не найдено')))]);}

}

class MZDocumentPreviewPage extends StatefulWidget {
 final String fileName;
 final Uint8List bytes;
 final int fileId;
 const MZDocumentPreviewPage({super.key,required this.fileName,required this.bytes,required this.fileId});
 @override State<MZDocumentPreviewPage> createState()=>_MZDocumentPreviewPageState();
}
class _MZDocumentPreviewPageState extends State<MZDocumentPreviewPage> {
 late final OfficeDocumentController controller;
 @override void initState(){
  super.initState();
  controller=OfficeDocumentController(
   viewOptions:const OfficeViewOptions(
    pagesScrollMode:OfficeScrollMode.continuousVertical,
    maxZoom:ZoomLevel.percent(500),
   ),
  );
  controller.load(DocumentSource.bytes(widget.bytes,fileName:widget.fileName));
 }
 @override void dispose(){controller.dispose();super.dispose();}
 Future<void> openExternally()async{
  final dir=await getTemporaryDirectory();
  final safe=widget.fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'),'_');
  final file=File(path.join(dir.path,'mz_${widget.fileId}_$safe'));
  await file.writeAsBytes(widget.bytes,flush:true);
  await OpenFilex.open(file.path);
 }
 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(
   title:Text(widget.fileName,maxLines:1,overflow:TextOverflow.ellipsis),
   actions:[
    IconButton(tooltip:'Открыть в другом приложении',onPressed:openExternally,icon:const Icon(Icons.open_in_new)),
   ],
  ),
  body:OfficeDocumentView(controller:controller),
 );
}
,caseSensitive:false).hasMatch(name);
 Widget _fileThumbnail(Map<String,Object?> item,{double size=54}){
  final name=(item['name']??'').toString();
  final data=item['data'];
  if(_isImageFile(name)&&data is Uint8List){
   return ClipRRect(borderRadius:BorderRadius.circular(10),child:SizedBox(width:size,height:size,child:Image.memory(data,fit:BoxFit.cover,errorBuilder:(_,__,___)=>Container(color:Theme.of(context).colorScheme.surfaceContainerHighest,child:const Icon(Icons.broken_image_outlined)))));
  }
  return Container(width:size,height:size,decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(10)),child:Icon(_fileIcon(name),size:size*.48,color:Theme.of(context).colorScheme.primary));
 }
 IconData _fileIcon(String name){
  final n=name.toLowerCase();
  if(n.endsWith('.pdf'))return Icons.picture_as_pdf;
  if(_isImageFile(n))return Icons.image;
  if(RegExp(r'\\.(xls|xlsx|csv)$').hasMatch(n))return Icons.table_chart;
  if(RegExp(r'\\.(doc|docx|txt)$').hasMatch(n))return Icons.description;
  return Icons.insert_drive_file;
 }
 String _sizeText(double bytes)=>bytes<1024?'${bytes.round()} Б':bytes<1048576?'${(bytes/1024).toStringAsFixed(1)} КБ':'${(bytes/1048576).toStringAsFixed(1)} МБ';
}

class MZSearchDelegate extends SearchDelegate<void>{
 final List<Map<String,Object?>> orders,clients,transactions,files,messages;final Future<void> Function(Map<String,Object?>) onOrder;final Future<void> Function(Map<String,Object?>) onClient;
 MZSearchDelegate({required this.orders,required this.clients,required this.transactions,required this.files,required this.messages,required this.onOrder,required this.onClient});
 @override String get searchFieldLabel=>'Поиск по всем разделам';
 @override List<Widget>? buildActions(BuildContext context)=>[IconButton(onPressed:()=>query='',icon:const Icon(Icons.clear))];
 @override Widget? buildLeading(BuildContext context)=>IconButton(onPressed:()=>close(context,null),icon:const Icon(Icons.arrow_back));
 @override Widget buildResults(BuildContext context)=>_results();
 @override Widget buildSuggestions(BuildContext context)=>_results();
 Widget _results(){final q=query.trim().toLowerCase();if(q.isEmpty)return const Center(child:Text('Введите номер заказа, клиента, сумму или слово из комментария'));final matchingOrders=orders.where((r)=>['number','customer','address','note','accepted','completed','status','area','rate','fixed_amount','contract_amount','advances_paid'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))||moneyFormat.format(accrued(r)).toLowerCase().contains(q)||moneyFormat.format(debt(r)).toLowerCase().contains(q)).toList();final matchingClients=clients.where((r)=>['name','phone','address','note'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))).toList();final matchingTransactions=transactions.where((r)=>['type','date','amount','note'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))).toList();final matchingFiles=files.where((r)=>(r['name']??'').toString().toLowerCase().contains(q)).toList();final matchingMessages=messages.where((r)=>(r['text']??'').toString().toLowerCase().contains(q)).toList();return ListView(children:[if(matchingOrders.isNotEmpty)const ListTile(title:Text('Заказы')), ...matchingOrders.map((r)=>ListTile(leading:const Icon(Icons.receipt_long),title:Text('Заказ №${r['number']}'),subtitle:Text('${r['customer']} · ${r['accepted']??''}'),onTap:()=>onOrder(r))),if(matchingClients.isNotEmpty)const ListTile(title:Text('Клиенты')), ...matchingClients.map((r)=>ListTile(leading:const Icon(Icons.person_outline),title:Text(r['name'] as String),subtitle:Text(r['phone'] as String),onTap:()=>onClient(r))),if(matchingTransactions.isNotEmpty)const ListTile(title:Text('Финансы')), ...matchingTransactions.map((r)=>ListTile(leading:const Icon(Icons.account_balance_wallet_outlined),title:Text('${r['type']=='payment'?'Поступление':'Выплата'} · ${moneyFormat.format(val(r['amount']))}'),subtitle:Text('${r['date']} · ${r['note']??''}'))),if(matchingFiles.isNotEmpty)const ListTile(title:Text('Файлы')), ...matchingFiles.map((r)=>ListTile(leading:const Icon(Icons.attach_file),title:Text(r['name'] as String),subtitle:Text('Заказ №${r['order_id']}'),onTap:(){final match=orders.where((o)=>o['id']==r['order_id']).toList();if(match.isNotEmpty)onOrder(match.first);})) ,if(matchingMessages.isNotEmpty)const ListTile(title:Text('Сообщения')), ...matchingMessages.map((r)=>ListTile(leading:const Icon(Icons.chat_bubble_outline),title:Text((r['text'] as String).length>80?'${(r['text'] as String).substring(0,80)}…':r['text'] as String),subtitle:Text('Заказ №${r['order_id']}'),onTap:(){final match=orders.where((o)=>o['id']==r['order_id']).toList();if(match.isNotEmpty)onOrder(match.first);})) ,if(matchingOrders.isEmpty&&matchingClients.isEmpty&&matchingTransactions.isEmpty&&matchingFiles.isEmpty&&matchingMessages.isEmpty)const Center(child:Padding(padding:EdgeInsets.all(30),child:Text('Ничего не найдено')))]);}

class MZDocumentPreviewPage extends StatefulWidget {
 final String fileName;
 final Uint8List bytes;
 final int fileId;
 const MZDocumentPreviewPage({super.key,required this.fileName,required this.bytes,required this.fileId});
 @override State<MZDocumentPreviewPage> createState()=>_MZDocumentPreviewPageState();
}
class _MZDocumentPreviewPageState extends State<MZDocumentPreviewPage> {
 late final OfficeDocumentController controller;
 @override void initState(){
  super.initState();
  controller=OfficeDocumentController(
   viewOptions:const OfficeViewOptions(
    pagesScrollMode:OfficeScrollMode.continuousVertical,
    maxZoom:ZoomLevel.percent(500),
   ),
  );
  controller.load(DocumentSource.bytes(widget.bytes,fileName:widget.fileName));
 }
 @override void dispose(){controller.dispose();super.dispose();}
 Future<void> openExternally()async{
  final dir=await getTemporaryDirectory();
  final safe=widget.fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'),'_');
  final file=File(path.join(dir.path,'mz_${widget.fileId}_$safe'));
  await file.writeAsBytes(widget.bytes,flush:true);
  await OpenFilex.open(file.path);
 }
 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(
   title:Text(widget.fileName,maxLines:1,overflow:TextOverflow.ellipsis),
   actions:[
    IconButton(tooltip:'Открыть в другом приложении',onPressed:openExternally,icon:const Icon(Icons.open_in_new)),
   ],
  ),
  body:OfficeDocumentView(controller:controller),
 );
}
).hasMatch(n))return Icons.table_chart;
  if(RegExp(r'\\.(doc|docx|txt)$').hasMatch(n))return Icons.description;
  return Icons.insert_drive_file;
 }
 String _sizeText(double bytes)=>bytes<1024?'${bytes.round()} Б':bytes<1048576?'${(bytes/1024).toStringAsFixed(1)} КБ':'${(bytes/1048576).toStringAsFixed(1)} МБ';
}

class MZSearchDelegate extends SearchDelegate<void>{
 final List<Map<String,Object?>> orders,clients,transactions,files,messages;final Future<void> Function(Map<String,Object?>) onOrder;final Future<void> Function(Map<String,Object?>) onClient;
 MZSearchDelegate({required this.orders,required this.clients,required this.transactions,required this.files,required this.messages,required this.onOrder,required this.onClient});
 @override String get searchFieldLabel=>'Поиск по всем разделам';
 @override List<Widget>? buildActions(BuildContext context)=>[IconButton(onPressed:()=>query='',icon:const Icon(Icons.clear))];
 @override Widget? buildLeading(BuildContext context)=>IconButton(onPressed:()=>close(context,null),icon:const Icon(Icons.arrow_back));
 @override Widget buildResults(BuildContext context)=>_results();
 @override Widget buildSuggestions(BuildContext context)=>_results();
 Widget _results(){final q=query.trim().toLowerCase();if(q.isEmpty)return const Center(child:Text('Введите номер заказа, клиента, сумму или слово из комментария'));final matchingOrders=orders.where((r)=>['number','customer','address','note','accepted','completed','status','area','rate','fixed_amount','contract_amount','advances_paid'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))||moneyFormat.format(accrued(r)).toLowerCase().contains(q)||moneyFormat.format(debt(r)).toLowerCase().contains(q)).toList();final matchingClients=clients.where((r)=>['name','phone','address','note'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))).toList();final matchingTransactions=transactions.where((r)=>['type','date','amount','note'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))).toList();final matchingFiles=files.where((r)=>(r['name']??'').toString().toLowerCase().contains(q)).toList();final matchingMessages=messages.where((r)=>(r['text']??'').toString().toLowerCase().contains(q)).toList();return ListView(children:[if(matchingOrders.isNotEmpty)const ListTile(title:Text('Заказы')), ...matchingOrders.map((r)=>ListTile(leading:const Icon(Icons.receipt_long),title:Text('Заказ №${r['number']}'),subtitle:Text('${r['customer']} · ${r['accepted']??''}'),onTap:()=>onOrder(r))),if(matchingClients.isNotEmpty)const ListTile(title:Text('Клиенты')), ...matchingClients.map((r)=>ListTile(leading:const Icon(Icons.person_outline),title:Text(r['name'] as String),subtitle:Text(r['phone'] as String),onTap:()=>onClient(r))),if(matchingTransactions.isNotEmpty)const ListTile(title:Text('Финансы')), ...matchingTransactions.map((r)=>ListTile(leading:const Icon(Icons.account_balance_wallet_outlined),title:Text('${r['type']=='payment'?'Поступление':'Выплата'} · ${moneyFormat.format(val(r['amount']))}'),subtitle:Text('${r['date']} · ${r['note']??''}'))),if(matchingFiles.isNotEmpty)const ListTile(title:Text('Файлы')), ...matchingFiles.map((r)=>ListTile(leading:const Icon(Icons.attach_file),title:Text(r['name'] as String),subtitle:Text('Заказ №${r['order_id']}'),onTap:(){final match=orders.where((o)=>o['id']==r['order_id']).toList();if(match.isNotEmpty)onOrder(match.first);})) ,if(matchingMessages.isNotEmpty)const ListTile(title:Text('Сообщения')), ...matchingMessages.map((r)=>ListTile(leading:const Icon(Icons.chat_bubble_outline),title:Text((r['text'] as String).length>80?'${(r['text'] as String).substring(0,80)}…':r['text'] as String),subtitle:Text('Заказ №${r['order_id']}'),onTap:(){final match=orders.where((o)=>o['id']==r['order_id']).toList();if(match.isNotEmpty)onOrder(match.first);})) ,if(matchingOrders.isEmpty&&matchingClients.isEmpty&&matchingTransactions.isEmpty&&matchingFiles.isEmpty&&matchingMessages.isEmpty)const Center(child:Padding(padding:EdgeInsets.all(30),child:Text('Ничего не найдено')))]);}

class MZDocumentPreviewPage extends StatefulWidget {
 final String fileName;
 final Uint8List bytes;
 final int fileId;
 const MZDocumentPreviewPage({super.key,required this.fileName,required this.bytes,required this.fileId});
 @override State<MZDocumentPreviewPage> createState()=>_MZDocumentPreviewPageState();
}
class _MZDocumentPreviewPageState extends State<MZDocumentPreviewPage> {
 late final OfficeDocumentController controller;
 @override void initState(){
  super.initState();
  controller=OfficeDocumentController(
   viewOptions:const OfficeViewOptions(
    pagesScrollMode:OfficeScrollMode.continuousVertical,
    maxZoom:ZoomLevel.percent(500),
   ),
  );
  controller.load(DocumentSource.bytes(widget.bytes,fileName:widget.fileName));
 }
 @override void dispose(){controller.dispose();super.dispose();}
 Future<void> openExternally()async{
  final dir=await getTemporaryDirectory();
  final safe=widget.fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'),'_');
  final file=File(path.join(dir.path,'mz_${widget.fileId}_$safe'));
  await file.writeAsBytes(widget.bytes,flush:true);
  await OpenFilex.open(file.path);
 }
 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(
   title:Text(widget.fileName,maxLines:1,overflow:TextOverflow.ellipsis),
   actions:[
    IconButton(tooltip:'Открыть в другом приложении',onPressed:openExternally,icon:const Icon(Icons.open_in_new)),
   ],
  ),
  body:OfficeDocumentView(controller:controller),
 );
}
,caseSensitive:false).hasMatch(name);
 Widget _fileThumbnail(Map<String,Object?> item,{double size=54}){
  final name=(item['name']??'').toString();
  final data=item['data'];
  if(_isImageFile(name)&&data is Uint8List){
   return ClipRRect(borderRadius:BorderRadius.circular(10),child:SizedBox(width:size,height:size,child:Image.memory(data,fit:BoxFit.cover,errorBuilder:(_,__,___)=>Container(color:Theme.of(context).colorScheme.surfaceContainerHighest,child:const Icon(Icons.broken_image_outlined)))));
  }
  return Container(width:size,height:size,decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(10)),child:Icon(_fileIcon(name),size:size*.48,color:Theme.of(context).colorScheme.primary));
 }
 IconData _fileIcon(String name){
  final n=name.toLowerCase();
  if(n.endsWith('.pdf'))return Icons.picture_as_pdf;
  if(_isImageFile(n))return Icons.image;
  if(RegExp(r'\\.(xls|xlsx|csv)$').hasMatch(n))return Icons.table_chart;
  if(RegExp(r'\\.(doc|docx|txt)$').hasMatch(n))return Icons.description;
  return Icons.insert_drive_file;
 }
 String _sizeText(double bytes)=>bytes<1024?'${bytes.round()} Б':bytes<1048576?'${(bytes/1024).toStringAsFixed(1)} КБ':'${(bytes/1048576).toStringAsFixed(1)} МБ';
}

class MZSearchDelegate extends SearchDelegate<void>{
 final List<Map<String,Object?>> orders,clients,transactions,files,messages;final Future<void> Function(Map<String,Object?>) onOrder;final Future<void> Function(Map<String,Object?>) onClient;
 MZSearchDelegate({required this.orders,required this.clients,required this.transactions,required this.files,required this.messages,required this.onOrder,required this.onClient});
 @override String get searchFieldLabel=>'Поиск по всем разделам';
 @override List<Widget>? buildActions(BuildContext context)=>[IconButton(onPressed:()=>query='',icon:const Icon(Icons.clear))];
 @override Widget? buildLeading(BuildContext context)=>IconButton(onPressed:()=>close(context,null),icon:const Icon(Icons.arrow_back));
 @override Widget buildResults(BuildContext context)=>_results();
 @override Widget buildSuggestions(BuildContext context)=>_results();
 Widget _results(){final q=query.trim().toLowerCase();if(q.isEmpty)return const Center(child:Text('Введите номер заказа, клиента, сумму или слово из комментария'));final matchingOrders=orders.where((r)=>['number','customer','address','note','accepted','completed','status','area','rate','fixed_amount','contract_amount','advances_paid'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))||moneyFormat.format(accrued(r)).toLowerCase().contains(q)||moneyFormat.format(debt(r)).toLowerCase().contains(q)).toList();final matchingClients=clients.where((r)=>['name','phone','address','note'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))).toList();final matchingTransactions=transactions.where((r)=>['type','date','amount','note'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))).toList();final matchingFiles=files.where((r)=>(r['name']??'').toString().toLowerCase().contains(q)).toList();final matchingMessages=messages.where((r)=>(r['text']??'').toString().toLowerCase().contains(q)).toList();return ListView(children:[if(matchingOrders.isNotEmpty)const ListTile(title:Text('Заказы')), ...matchingOrders.map((r)=>ListTile(leading:const Icon(Icons.receipt_long),title:Text('Заказ №${r['number']}'),subtitle:Text('${r['customer']} · ${r['accepted']??''}'),onTap:()=>onOrder(r))),if(matchingClients.isNotEmpty)const ListTile(title:Text('Клиенты')), ...matchingClients.map((r)=>ListTile(leading:const Icon(Icons.person_outline),title:Text(r['name'] as String),subtitle:Text(r['phone'] as String),onTap:()=>onClient(r))),if(matchingTransactions.isNotEmpty)const ListTile(title:Text('Финансы')), ...matchingTransactions.map((r)=>ListTile(leading:const Icon(Icons.account_balance_wallet_outlined),title:Text('${r['type']=='payment'?'Поступление':'Выплата'} · ${moneyFormat.format(val(r['amount']))}'),subtitle:Text('${r['date']} · ${r['note']??''}'))),if(matchingFiles.isNotEmpty)const ListTile(title:Text('Файлы')), ...matchingFiles.map((r)=>ListTile(leading:const Icon(Icons.attach_file),title:Text(r['name'] as String),subtitle:Text('Заказ №${r['order_id']}'),onTap:(){final match=orders.where((o)=>o['id']==r['order_id']).toList();if(match.isNotEmpty)onOrder(match.first);})) ,if(matchingMessages.isNotEmpty)const ListTile(title:Text('Сообщения')), ...matchingMessages.map((r)=>ListTile(leading:const Icon(Icons.chat_bubble_outline),title:Text((r['text'] as String).length>80?'${(r['text'] as String).substring(0,80)}…':r['text'] as String),subtitle:Text('Заказ №${r['order_id']}'),onTap:(){final match=orders.where((o)=>o['id']==r['order_id']).toList();if(match.isNotEmpty)onOrder(match.first);})) ,if(matchingOrders.isEmpty&&matchingClients.isEmpty&&matchingTransactions.isEmpty&&matchingFiles.isEmpty&&matchingMessages.isEmpty)const Center(child:Padding(padding:EdgeInsets.all(30),child:Text('Ничего не найдено')))]);}

class MZDocumentPreviewPage extends StatefulWidget {
 final String fileName;
 final Uint8List bytes;
 final int fileId;
 const MZDocumentPreviewPage({super.key,required this.fileName,required this.bytes,required this.fileId});
 @override State<MZDocumentPreviewPage> createState()=>_MZDocumentPreviewPageState();
}
class _MZDocumentPreviewPageState extends State<MZDocumentPreviewPage> {
 late final OfficeDocumentController controller;
 @override void initState(){
  super.initState();
  controller=OfficeDocumentController(
   viewOptions:const OfficeViewOptions(
    pagesScrollMode:OfficeScrollMode.continuousVertical,
    maxZoom:ZoomLevel.percent(500),
   ),
  );
  controller.load(DocumentSource.bytes(widget.bytes,fileName:widget.fileName));
 }
 @override void dispose(){controller.dispose();super.dispose();}
 Future<void> openExternally()async{
  final dir=await getTemporaryDirectory();
  final safe=widget.fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'),'_');
  final file=File(path.join(dir.path,'mz_${widget.fileId}_$safe'));
  await file.writeAsBytes(widget.bytes,flush:true);
  await OpenFilex.open(file.path);
 }
 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(
   title:Text(widget.fileName,maxLines:1,overflow:TextOverflow.ellipsis),
   actions:[
    IconButton(tooltip:'Открыть в другом приложении',onPressed:openExternally,icon:const Icon(Icons.open_in_new)),
   ],
  ),
  body:OfficeDocumentView(controller:controller),
 );
}
).hasMatch(n))return Icons.description;
  return Icons.insert_drive_file;
 }
 String _sizeText(double bytes)=>bytes<1024?'${bytes.round()} Б':bytes<1048576?'${(bytes/1024).toStringAsFixed(1)} КБ':'${(bytes/1048576).toStringAsFixed(1)} МБ';
}

class MZSearchDelegate extends SearchDelegate<void>{
 final List<Map<String,Object?>> orders,clients,transactions,files,messages;final Future<void> Function(Map<String,Object?>) onOrder;final Future<void> Function(Map<String,Object?>) onClient;
 MZSearchDelegate({required this.orders,required this.clients,required this.transactions,required this.files,required this.messages,required this.onOrder,required this.onClient});
 @override String get searchFieldLabel=>'Поиск по всем разделам';
 @override List<Widget>? buildActions(BuildContext context)=>[IconButton(onPressed:()=>query='',icon:const Icon(Icons.clear))];
 @override Widget? buildLeading(BuildContext context)=>IconButton(onPressed:()=>close(context,null),icon:const Icon(Icons.arrow_back));
 @override Widget buildResults(BuildContext context)=>_results();
 @override Widget buildSuggestions(BuildContext context)=>_results();
 Widget _results(){final q=query.trim().toLowerCase();if(q.isEmpty)return const Center(child:Text('Введите номер заказа, клиента, сумму или слово из комментария'));final matchingOrders=orders.where((r)=>['number','customer','address','note','accepted','completed','status','area','rate','fixed_amount','contract_amount','advances_paid'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))||moneyFormat.format(accrued(r)).toLowerCase().contains(q)||moneyFormat.format(debt(r)).toLowerCase().contains(q)).toList();final matchingClients=clients.where((r)=>['name','phone','address','note'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))).toList();final matchingTransactions=transactions.where((r)=>['type','date','amount','note'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))).toList();final matchingFiles=files.where((r)=>(r['name']??'').toString().toLowerCase().contains(q)).toList();final matchingMessages=messages.where((r)=>(r['text']??'').toString().toLowerCase().contains(q)).toList();return ListView(children:[if(matchingOrders.isNotEmpty)const ListTile(title:Text('Заказы')), ...matchingOrders.map((r)=>ListTile(leading:const Icon(Icons.receipt_long),title:Text('Заказ №${r['number']}'),subtitle:Text('${r['customer']} · ${r['accepted']??''}'),onTap:()=>onOrder(r))),if(matchingClients.isNotEmpty)const ListTile(title:Text('Клиенты')), ...matchingClients.map((r)=>ListTile(leading:const Icon(Icons.person_outline),title:Text(r['name'] as String),subtitle:Text(r['phone'] as String),onTap:()=>onClient(r))),if(matchingTransactions.isNotEmpty)const ListTile(title:Text('Финансы')), ...matchingTransactions.map((r)=>ListTile(leading:const Icon(Icons.account_balance_wallet_outlined),title:Text('${r['type']=='payment'?'Поступление':'Выплата'} · ${moneyFormat.format(val(r['amount']))}'),subtitle:Text('${r['date']} · ${r['note']??''}'))),if(matchingFiles.isNotEmpty)const ListTile(title:Text('Файлы')), ...matchingFiles.map((r)=>ListTile(leading:const Icon(Icons.attach_file),title:Text(r['name'] as String),subtitle:Text('Заказ №${r['order_id']}'),onTap:(){final match=orders.where((o)=>o['id']==r['order_id']).toList();if(match.isNotEmpty)onOrder(match.first);})) ,if(matchingMessages.isNotEmpty)const ListTile(title:Text('Сообщения')), ...matchingMessages.map((r)=>ListTile(leading:const Icon(Icons.chat_bubble_outline),title:Text((r['text'] as String).length>80?'${(r['text'] as String).substring(0,80)}…':r['text'] as String),subtitle:Text('Заказ №${r['order_id']}'),onTap:(){final match=orders.where((o)=>o['id']==r['order_id']).toList();if(match.isNotEmpty)onOrder(match.first);})) ,if(matchingOrders.isEmpty&&matchingClients.isEmpty&&matchingTransactions.isEmpty&&matchingFiles.isEmpty&&matchingMessages.isEmpty)const Center(child:Padding(padding:EdgeInsets.all(30),child:Text('Ничего не найдено')))]);}

class MZDocumentPreviewPage extends StatefulWidget {
 final String fileName;
 final Uint8List bytes;
 final int fileId;
 const MZDocumentPreviewPage({super.key,required this.fileName,required this.bytes,required this.fileId});
 @override State<MZDocumentPreviewPage> createState()=>_MZDocumentPreviewPageState();
}
class _MZDocumentPreviewPageState extends State<MZDocumentPreviewPage> {
 late final OfficeDocumentController controller;
 @override void initState(){
  super.initState();
  controller=OfficeDocumentController(
   viewOptions:const OfficeViewOptions(
    pagesScrollMode:OfficeScrollMode.continuousVertical,
    maxZoom:ZoomLevel.percent(500),
   ),
  );
  controller.load(DocumentSource.bytes(widget.bytes,fileName:widget.fileName));
 }
 @override void dispose(){controller.dispose();super.dispose();}
 Future<void> openExternally()async{
  final dir=await getTemporaryDirectory();
  final safe=widget.fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'),'_');
  final file=File(path.join(dir.path,'mz_${widget.fileId}_$safe'));
  await file.writeAsBytes(widget.bytes,flush:true);
  await OpenFilex.open(file.path);
 }
 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(
   title:Text(widget.fileName,maxLines:1,overflow:TextOverflow.ellipsis),
   actions:[
    IconButton(tooltip:'Открыть в другом приложении',onPressed:openExternally,icon:const Icon(Icons.open_in_new)),
   ],
  ),
  body:OfficeDocumentView(controller:controller),
 );
}
,caseSensitive:false).hasMatch(name);
 Widget _fileThumbnail(Map<String,Object?> item,{double size=54}){
  final name=(item['name']??'').toString();
  final data=item['data'];
  if(_isImageFile(name)&&data is Uint8List){
   return ClipRRect(borderRadius:BorderRadius.circular(10),child:SizedBox(width:size,height:size,child:Image.memory(data,fit:BoxFit.cover,errorBuilder:(_,__,___)=>Container(color:Theme.of(context).colorScheme.surfaceContainerHighest,child:const Icon(Icons.broken_image_outlined)))));
  }
  return Container(width:size,height:size,decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(10)),child:Icon(_fileIcon(name),size:size*.48,color:Theme.of(context).colorScheme.primary));
 }
 IconData _fileIcon(String name){
  final n=name.toLowerCase();
  if(n.endsWith('.pdf'))return Icons.picture_as_pdf;
  if(_isImageFile(n))return Icons.image;
  if(RegExp(r'\\.(xls|xlsx|csv)$').hasMatch(n))return Icons.table_chart;
  if(RegExp(r'\\.(doc|docx|txt)$').hasMatch(n))return Icons.description;
  return Icons.insert_drive_file;
 }
 String _sizeText(double bytes)=>bytes<1024?'${bytes.round()} Б':bytes<1048576?'${(bytes/1024).toStringAsFixed(1)} КБ':'${(bytes/1048576).toStringAsFixed(1)} МБ';
}

class MZSearchDelegate extends SearchDelegate<void>{
 final List<Map<String,Object?>> orders,clients,transactions,files,messages;final Future<void> Function(Map<String,Object?>) onOrder;final Future<void> Function(Map<String,Object?>) onClient;
 MZSearchDelegate({required this.orders,required this.clients,required this.transactions,required this.files,required this.messages,required this.onOrder,required this.onClient});
 @override String get searchFieldLabel=>'Поиск по всем разделам';
 @override List<Widget>? buildActions(BuildContext context)=>[IconButton(onPressed:()=>query='',icon:const Icon(Icons.clear))];
 @override Widget? buildLeading(BuildContext context)=>IconButton(onPressed:()=>close(context,null),icon:const Icon(Icons.arrow_back));
 @override Widget buildResults(BuildContext context)=>_results();
 @override Widget buildSuggestions(BuildContext context)=>_results();
 Widget _results(){final q=query.trim().toLowerCase();if(q.isEmpty)return const Center(child:Text('Введите номер заказа, клиента, сумму или слово из комментария'));final matchingOrders=orders.where((r)=>['number','customer','address','note','accepted','completed','status','area','rate','fixed_amount','contract_amount','advances_paid'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))||moneyFormat.format(accrued(r)).toLowerCase().contains(q)||moneyFormat.format(debt(r)).toLowerCase().contains(q)).toList();final matchingClients=clients.where((r)=>['name','phone','address','note'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))).toList();final matchingTransactions=transactions.where((r)=>['type','date','amount','note'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))).toList();final matchingFiles=files.where((r)=>(r['name']??'').toString().toLowerCase().contains(q)).toList();final matchingMessages=messages.where((r)=>(r['text']??'').toString().toLowerCase().contains(q)).toList();return ListView(children:[if(matchingOrders.isNotEmpty)const ListTile(title:Text('Заказы')), ...matchingOrders.map((r)=>ListTile(leading:const Icon(Icons.receipt_long),title:Text('Заказ №${r['number']}'),subtitle:Text('${r['customer']} · ${r['accepted']??''}'),onTap:()=>onOrder(r))),if(matchingClients.isNotEmpty)const ListTile(title:Text('Клиенты')), ...matchingClients.map((r)=>ListTile(leading:const Icon(Icons.person_outline),title:Text(r['name'] as String),subtitle:Text(r['phone'] as String),onTap:()=>onClient(r))),if(matchingTransactions.isNotEmpty)const ListTile(title:Text('Финансы')), ...matchingTransactions.map((r)=>ListTile(leading:const Icon(Icons.account_balance_wallet_outlined),title:Text('${r['type']=='payment'?'Поступление':'Выплата'} · ${moneyFormat.format(val(r['amount']))}'),subtitle:Text('${r['date']} · ${r['note']??''}'))),if(matchingFiles.isNotEmpty)const ListTile(title:Text('Файлы')), ...matchingFiles.map((r)=>ListTile(leading:const Icon(Icons.attach_file),title:Text(r['name'] as String),subtitle:Text('Заказ №${r['order_id']}'),onTap:(){final match=orders.where((o)=>o['id']==r['order_id']).toList();if(match.isNotEmpty)onOrder(match.first);})) ,if(matchingMessages.isNotEmpty)const ListTile(title:Text('Сообщения')), ...matchingMessages.map((r)=>ListTile(leading:const Icon(Icons.chat_bubble_outline),title:Text((r['text'] as String).length>80?'${(r['text'] as String).substring(0,80)}…':r['text'] as String),subtitle:Text('Заказ №${r['order_id']}'),onTap:(){final match=orders.where((o)=>o['id']==r['order_id']).toList();if(match.isNotEmpty)onOrder(match.first);})) ,if(matchingOrders.isEmpty&&matchingClients.isEmpty&&matchingTransactions.isEmpty&&matchingFiles.isEmpty&&matchingMessages.isEmpty)const Center(child:Padding(padding:EdgeInsets.all(30),child:Text('Ничего не найдено')))]);}

class MZDocumentPreviewPage extends StatefulWidget {
 final String fileName;
 final Uint8List bytes;
 final int fileId;
 const MZDocumentPreviewPage({super.key,required this.fileName,required this.bytes,required this.fileId});
 @override State<MZDocumentPreviewPage> createState()=>_MZDocumentPreviewPageState();
}
class _MZDocumentPreviewPageState extends State<MZDocumentPreviewPage> {
 late final OfficeDocumentController controller;
 @override void initState(){
  super.initState();
  controller=OfficeDocumentController(
   viewOptions:const OfficeViewOptions(
    pagesScrollMode:OfficeScrollMode.continuousVertical,
    maxZoom:ZoomLevel.percent(500),
   ),
  );
  controller.load(DocumentSource.bytes(widget.bytes,fileName:widget.fileName));
 }
 @override void dispose(){controller.dispose();super.dispose();}
 Future<void> openExternally()async{
  final dir=await getTemporaryDirectory();
  final safe=widget.fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'),'_');
  final file=File(path.join(dir.path,'mz_${widget.fileId}_$safe'));
  await file.writeAsBytes(widget.bytes,flush:true);
  await OpenFilex.open(file.path);
 }
 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(
   title:Text(widget.fileName,maxLines:1,overflow:TextOverflow.ellipsis),
   actions:[
    IconButton(tooltip:'Открыть в другом приложении',onPressed:openExternally,icon:const Icon(Icons.open_in_new)),
   ],
  ),
  body:OfficeDocumentView(controller:controller),
 );
}
).hasMatch(n))return Icons.table_chart;
  if(RegExp(r'\\.(doc|docx|txt)$').hasMatch(n))return Icons.description;
  return Icons.insert_drive_file;
 }
 String _sizeText(double bytes)=>bytes<1024?'${bytes.round()} Б':bytes<1048576?'${(bytes/1024).toStringAsFixed(1)} КБ':'${(bytes/1048576).toStringAsFixed(1)} МБ';
}

class MZSearchDelegate extends SearchDelegate<void>{
 final List<Map<String,Object?>> orders,clients,transactions,files,messages;final Future<void> Function(Map<String,Object?>) onOrder;final Future<void> Function(Map<String,Object?>) onClient;
 MZSearchDelegate({required this.orders,required this.clients,required this.transactions,required this.files,required this.messages,required this.onOrder,required this.onClient});
 @override String get searchFieldLabel=>'Поиск по всем разделам';
 @override List<Widget>? buildActions(BuildContext context)=>[IconButton(onPressed:()=>query='',icon:const Icon(Icons.clear))];
 @override Widget? buildLeading(BuildContext context)=>IconButton(onPressed:()=>close(context,null),icon:const Icon(Icons.arrow_back));
 @override Widget buildResults(BuildContext context)=>_results();
 @override Widget buildSuggestions(BuildContext context)=>_results();
 Widget _results(){final q=query.trim().toLowerCase();if(q.isEmpty)return const Center(child:Text('Введите номер заказа, клиента, сумму или слово из комментария'));final matchingOrders=orders.where((r)=>['number','customer','address','note','accepted','completed','status','area','rate','fixed_amount','contract_amount','advances_paid'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))||moneyFormat.format(accrued(r)).toLowerCase().contains(q)||moneyFormat.format(debt(r)).toLowerCase().contains(q)).toList();final matchingClients=clients.where((r)=>['name','phone','address','note'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))).toList();final matchingTransactions=transactions.where((r)=>['type','date','amount','note'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))).toList();final matchingFiles=files.where((r)=>(r['name']??'').toString().toLowerCase().contains(q)).toList();final matchingMessages=messages.where((r)=>(r['text']??'').toString().toLowerCase().contains(q)).toList();return ListView(children:[if(matchingOrders.isNotEmpty)const ListTile(title:Text('Заказы')), ...matchingOrders.map((r)=>ListTile(leading:const Icon(Icons.receipt_long),title:Text('Заказ №${r['number']}'),subtitle:Text('${r['customer']} · ${r['accepted']??''}'),onTap:()=>onOrder(r))),if(matchingClients.isNotEmpty)const ListTile(title:Text('Клиенты')), ...matchingClients.map((r)=>ListTile(leading:const Icon(Icons.person_outline),title:Text(r['name'] as String),subtitle:Text(r['phone'] as String),onTap:()=>onClient(r))),if(matchingTransactions.isNotEmpty)const ListTile(title:Text('Финансы')), ...matchingTransactions.map((r)=>ListTile(leading:const Icon(Icons.account_balance_wallet_outlined),title:Text('${r['type']=='payment'?'Поступление':'Выплата'} · ${moneyFormat.format(val(r['amount']))}'),subtitle:Text('${r['date']} · ${r['note']??''}'))),if(matchingFiles.isNotEmpty)const ListTile(title:Text('Файлы')), ...matchingFiles.map((r)=>ListTile(leading:const Icon(Icons.attach_file),title:Text(r['name'] as String),subtitle:Text('Заказ №${r['order_id']}'),onTap:(){final match=orders.where((o)=>o['id']==r['order_id']).toList();if(match.isNotEmpty)onOrder(match.first);})) ,if(matchingMessages.isNotEmpty)const ListTile(title:Text('Сообщения')), ...matchingMessages.map((r)=>ListTile(leading:const Icon(Icons.chat_bubble_outline),title:Text((r['text'] as String).length>80?'${(r['text'] as String).substring(0,80)}…':r['text'] as String),subtitle:Text('Заказ №${r['order_id']}'),onTap:(){final match=orders.where((o)=>o['id']==r['order_id']).toList();if(match.isNotEmpty)onOrder(match.first);})) ,if(matchingOrders.isEmpty&&matchingClients.isEmpty&&matchingTransactions.isEmpty&&matchingFiles.isEmpty&&matchingMessages.isEmpty)const Center(child:Padding(padding:EdgeInsets.all(30),child:Text('Ничего не найдено')))]);}

class MZDocumentPreviewPage extends StatefulWidget {
 final String fileName;
 final Uint8List bytes;
 final int fileId;
 const MZDocumentPreviewPage({super.key,required this.fileName,required this.bytes,required this.fileId});
 @override State<MZDocumentPreviewPage> createState()=>_MZDocumentPreviewPageState();
}
class _MZDocumentPreviewPageState extends State<MZDocumentPreviewPage> {
 late final OfficeDocumentController controller;
 @override void initState(){
  super.initState();
  controller=OfficeDocumentController(
   viewOptions:const OfficeViewOptions(
    pagesScrollMode:OfficeScrollMode.continuousVertical,
    maxZoom:ZoomLevel.percent(500),
   ),
  );
  controller.load(DocumentSource.bytes(widget.bytes,fileName:widget.fileName));
 }
 @override void dispose(){controller.dispose();super.dispose();}
 Future<void> openExternally()async{
  final dir=await getTemporaryDirectory();
  final safe=widget.fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'),'_');
  final file=File(path.join(dir.path,'mz_${widget.fileId}_$safe'));
  await file.writeAsBytes(widget.bytes,flush:true);
  await OpenFilex.open(file.path);
 }
 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(
   title:Text(widget.fileName,maxLines:1,overflow:TextOverflow.ellipsis),
   actions:[
    IconButton(tooltip:'Открыть в другом приложении',onPressed:openExternally,icon:const Icon(Icons.open_in_new)),
   ],
  ),
  body:OfficeDocumentView(controller:controller),
 );
}
,caseSensitive:false).hasMatch(name);
 Widget _fileThumbnail(Map<String,Object?> item,{double size=54}){
  final name=(item['name']??'').toString();
  final data=item['data'];
  if(_isImageFile(name)&&data is Uint8List){
   return ClipRRect(borderRadius:BorderRadius.circular(10),child:SizedBox(width:size,height:size,child:Image.memory(data,fit:BoxFit.cover,errorBuilder:(_,__,___)=>Container(color:Theme.of(context).colorScheme.surfaceContainerHighest,child:const Icon(Icons.broken_image_outlined)))));
  }
  return Container(width:size,height:size,decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(10)),child:Icon(_fileIcon(name),size:size*.48,color:Theme.of(context).colorScheme.primary));
 }
 IconData _fileIcon(String name){
  final n=name.toLowerCase();
  if(n.endsWith('.pdf'))return Icons.picture_as_pdf;
  if(_isImageFile(n))return Icons.image;
  if(RegExp(r'\\.(xls|xlsx|csv)$').hasMatch(n))return Icons.table_chart;
  if(RegExp(r'\\.(doc|docx|txt)$').hasMatch(n))return Icons.description;
  return Icons.insert_drive_file;
 }
 String _sizeText(double bytes)=>bytes<1024?'${bytes.round()} Б':bytes<1048576?'${(bytes/1024).toStringAsFixed(1)} КБ':'${(bytes/1048576).toStringAsFixed(1)} МБ';
}

class MZSearchDelegate extends SearchDelegate<void>{
 final List<Map<String,Object?>> orders,clients,transactions,files,messages;final Future<void> Function(Map<String,Object?>) onOrder;final Future<void> Function(Map<String,Object?>) onClient;
 MZSearchDelegate({required this.orders,required this.clients,required this.transactions,required this.files,required this.messages,required this.onOrder,required this.onClient});
 @override String get searchFieldLabel=>'Поиск по всем разделам';
 @override List<Widget>? buildActions(BuildContext context)=>[IconButton(onPressed:()=>query='',icon:const Icon(Icons.clear))];
 @override Widget? buildLeading(BuildContext context)=>IconButton(onPressed:()=>close(context,null),icon:const Icon(Icons.arrow_back));
 @override Widget buildResults(BuildContext context)=>_results();
 @override Widget buildSuggestions(BuildContext context)=>_results();
 Widget _results(){final q=query.trim().toLowerCase();if(q.isEmpty)return const Center(child:Text('Введите номер заказа, клиента, сумму или слово из комментария'));final matchingOrders=orders.where((r)=>['number','customer','address','note','accepted','completed','status','area','rate','fixed_amount','contract_amount','advances_paid'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))||moneyFormat.format(accrued(r)).toLowerCase().contains(q)||moneyFormat.format(debt(r)).toLowerCase().contains(q)).toList();final matchingClients=clients.where((r)=>['name','phone','address','note'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))).toList();final matchingTransactions=transactions.where((r)=>['type','date','amount','note'].any((k)=>(r[k]??'').toString().toLowerCase().contains(q))).toList();final matchingFiles=files.where((r)=>(r['name']??'').toString().toLowerCase().contains(q)).toList();final matchingMessages=messages.where((r)=>(r['text']??'').toString().toLowerCase().contains(q)).toList();return ListView(children:[if(matchingOrders.isNotEmpty)const ListTile(title:Text('Заказы')), ...matchingOrders.map((r)=>ListTile(leading:const Icon(Icons.receipt_long),title:Text('Заказ №${r['number']}'),subtitle:Text('${r['customer']} · ${r['accepted']??''}'),onTap:()=>onOrder(r))),if(matchingClients.isNotEmpty)const ListTile(title:Text('Клиенты')), ...matchingClients.map((r)=>ListTile(leading:const Icon(Icons.person_outline),title:Text(r['name'] as String),subtitle:Text(r['phone'] as String),onTap:()=>onClient(r))),if(matchingTransactions.isNotEmpty)const ListTile(title:Text('Финансы')), ...matchingTransactions.map((r)=>ListTile(leading:const Icon(Icons.account_balance_wallet_outlined),title:Text('${r['type']=='payment'?'Поступление':'Выплата'} · ${moneyFormat.format(val(r['amount']))}'),subtitle:Text('${r['date']} · ${r['note']??''}'))),if(matchingFiles.isNotEmpty)const ListTile(title:Text('Файлы')), ...matchingFiles.map((r)=>ListTile(leading:const Icon(Icons.attach_file),title:Text(r['name'] as String),subtitle:Text('Заказ №${r['order_id']}'),onTap:(){final match=orders.where((o)=>o['id']==r['order_id']).toList();if(match.isNotEmpty)onOrder(match.first);})) ,if(matchingMessages.isNotEmpty)const ListTile(title:Text('Сообщения')), ...matchingMessages.map((r)=>ListTile(leading:const Icon(Icons.chat_bubble_outline),title:Text((r['text'] as String).length>80?'${(r['text'] as String).substring(0,80)}…':r['text'] as String),subtitle:Text('Заказ №${r['order_id']}'),onTap:(){final match=orders.where((o)=>o['id']==r['order_id']).toList();if(match.isNotEmpty)onOrder(match.first);})) ,if(matchingOrders.isEmpty&&matchingClients.isEmpty&&matchingTransactions.isEmpty&&matchingFiles.isEmpty&&matchingMessages.isEmpty)const Center(child:Padding(padding:EdgeInsets.all(30),child:Text('Ничего не найдено')))]);}

class MZDocumentPreviewPage extends StatefulWidget {
 final String fileName;
 final Uint8List bytes;
 final int fileId;
 const MZDocumentPreviewPage({super.key,required this.fileName,required this.bytes,required this.fileId});
 @override State<MZDocumentPreviewPage> createState()=>_MZDocumentPreviewPageState();
}
class _MZDocumentPreviewPageState extends State<MZDocumentPreviewPage> {
 late final OfficeDocumentController controller;
 @override void initState(){
  super.initState();
  controller=OfficeDocumentController(
   viewOptions:const OfficeViewOptions(
    pagesScrollMode:OfficeScrollMode.continuousVertical,
    maxZoom:ZoomLevel.percent(500),
   ),
  );
  controller.load(DocumentSource.bytes(widget.bytes,fileName:widget.fileName));
 }
 @override void dispose(){controller.dispose();super.dispose();}
 Future<void> openExternally()async{
  final dir=await getTemporaryDirectory();
  final safe=widget.fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'),'_');
  final file=File(path.join(dir.path,'mz_${widget.fileId}_$safe'));
  await file.writeAsBytes(widget.bytes,flush:true);
  await OpenFilex.open(file.path);
 }
 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(
   title:Text(widget.fileName,maxLines:1,overflow:TextOverflow.ellipsis),
   actions:[
    IconButton(tooltip:'Открыть в другом приложении',onPressed:openExternally,icon:const Icon(Icons.open_in_new)),
   ],
  ),
  body:OfficeDocumentView(controller:controller),
 );
}
