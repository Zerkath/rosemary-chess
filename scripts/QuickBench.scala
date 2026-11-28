// Scratch JMH harness: measure one function without building the @Benchmark suite.
//
//   ./gradlew -q publishToMavenLocal
//   scala-cli --power run scripts/QuickBench.scala --jmh -- -f 2 -wi 4 -w 300ms -i 6 -r 300ms
//
// `--jmh` supplies jmh-core and the annotation processor; args after `--` go to JMH
// (`-l` lists, `-prof gc` adds allocation rates). The `package` clause below is why this
// is a `.scala` file: it grants access to the package-private generators, and scripts
// (`.sc`) cannot declare one. If JMH codegen fails after renaming classes: `scala-cli clean .`

//> using repository m2Local
//> using dep rosemary:rosemary-chess:0.0.1-SNAPSHOT
//> using javaOpt -Xms1g -Xmx2g

package rosemary.generation

import java.util.concurrent.TimeUnit
import org.openjdk.jmh.annotations.*
import rosemary.board.*
import rosemary.types.*
import scala.compiletime.uninitialized

@State(Scope.Thread)
@BenchmarkMode(Array(Mode.AverageTime))
@OutputTimeUnit(TimeUnit.NANOSECONDS)
@Warmup(iterations = 4, time = 300, timeUnit = TimeUnit.MILLISECONDS)
@Measurement(iterations = 6, time = 300, timeUnit = TimeUnit.MILLISECONDS)
@Fork(2)
class QuickBench:

  private val fens = Array(
    FenUtils.default_fen,
    "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1"
  )

  var states: Array[BoardState] = uninitialized
  val moves: Moves = new Moves(64)
  private var cursor = 0

  @Setup(Level.Trial)
  def setup(): Unit = states = Corpus.fromFens(fens, 2)

  @Setup(Level.Iteration)
  def reset(): Unit = moves.clear()

  def next(): BoardState =
    cursor = (cursor + 1) % states.length
    states(cursor)

  /** Swap the body for whatever you are measuring. */
  @Benchmark
  def generate(): Int =
    MoveGenerator.generatePseudoLegalMoves(next(), moves)
    moves.size

object Corpus:

  /** Positions from a perft walk, so the benchmark sees varied material and branching. */
  def fromFens(fens: Array[String], depth: Int): Array[BoardState] =
    val out = scala.collection.mutable.ArrayBuffer.empty[BoardState]
    def walk(bs: BoardState, d: Int): Unit =
      out += bs
      if d > 1 then
        val m = MoveGenerator.getLegalMoves(bs)
        for i <- 0 until m.size do walk(Mover.makeMove(bs, m.getShort(i)), d - 1)
    for fen <- fens do walk(FenUtils.parseFen(fen), depth)
    out.toArray
